/* TLS for clients, on top of the sockets of os.c: SChannel on Windows, OpenSSL (1.1 or 3) of the system on POSIX. Both are loaded when the
   first https connection is made, so programs do not depend on them. Only programs that can open TLS connections link this file.

     i64 cys_tls_connect(i64 sock, CyS host, bool verify)   handshake over an open socket. The certificate must be valid, trusted by
                                                               the system and made out to `host`, unless verify is false.
     void cys_tls_send(i64 h, CyListU8* data)
     CyListU8* cys_tls_recv(i64 h, i64 max)                    1 to max bytes, or an empty list after the peer's close_notify. A stream that
                                                               ends without one raises: somebody may have cut it.
     void cys_tls_close(i64 h)                                 says goodbye and forgets the keys; the socket stays open
   Failures raise OSError; the text of a refused certificate or handshake starts with "TLS: ". */
#include "internal.h"
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#ifdef _WIN32
#define SECURITY_WIN32
#define SCHANNEL_USE_BLACKLISTS
#include <winsock2.h>
#include <windows.h>
#include <winternl.h>
#include <security.h>
#include <schannel.h>
#else
#include <dlfcn.h>
#include <arpa/inet.h>
#endif

void cys_tcp_send(i64 h, CyListU8* data);
CyListU8* cys_tcp_recv(i64 h, i64 max);

#undef MIN
#undef MAX
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

static CyListU8* bytes(const void* p, size_t n) {
  CyListU8* l = cy_alloc(sizeof(CyListU8), CY_T_LIST_U8);
  if (!n) return l;
  char* buf = cy_alloc(8 + n, CY_T_BUF_U8);
  memcpy(buf + 8, p, n);
  l->data = (u8*)buf + 8;
  CY_SET_LEN(l, (i64)n);
  CY_SET_CAP(l, (i64)n);
  return l;
}

typedef struct Buf { u8* p; size_t at, len, cap; } Buf; /* the bytes [at, len) wait to be used */
static void need(Buf* b, size_t more) {
  if (b->at) { memmove(b->p, b->p + b->at, b->len - b->at); b->len -= b->at; b->at = 0; }
  if (b->cap - b->len >= more) return;
  size_t cap = MAX(b->cap * 2, b->len + more + 4096);
  u8* p = realloc(b->p, cap);
  if (!p) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  b->p = p;
  b->cap = cap;
}
static void put(Buf* b, const void* p, size_t n) {
  if (!n) return;
  need(b, n);
  memcpy(b->p + b->len, p, n);
  b->len += n;
}

typedef struct Tls {
  i64 sock;
  bool ready, ended;
  char* host;
  Buf in, plain; /* encrypted input that is not complete yet; decrypted bytes that nobody has asked for yet */
#ifdef _WIN32
  CredHandle cred;
  CtxtHandle ctx;
  bool have_cred, have_ctx, verify;
  wchar_t* name;
  SecPkgContext_StreamSizes sizes;
#else
  void *ctx, *ssl, *rd, *wr;
#endif
} Tls;

static __attribute__((unused)) void send_raw(Tls* t, const void* p, size_t n) {
  if (!n) return;
  cys_tcp_send(t->sock, bytes(p, n));
}
static __attribute__((noinline)) void try_send(Tls* t, CyListU8* l) { /* last words, which may not get through */
  CyHandler h;
  if (CY_TRY(h)) { cys_tcp_send(t->sock, l); CY_POP(h); }
}
static bool receive(Tls* t) { /* false at the end of the stream */
  CyListU8* l = cys_tcp_recv(t->sock, 65536);
  put(&t->in, l->data, (size_t)CY_LEN(l));
  return CY_LEN(l) > 0;
}
static CY_COLD CY_NORET void refuse(Tls* t, const char* why) { cy_raise(CY_E_OS, NULL, "TLS: %s: '%s'", why, t->host); }

#ifdef _WIN32
/* ------------------------------------------------------------------ SChannel */
static PSecurityFunctionTableW api;
static void load(void) {
  if (__atomic_load_n(&api, __ATOMIC_ACQUIRE)) return;
  HMODULE m = LoadLibraryExW(L"secur32.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
  PSecurityFunctionTableW (*init)(void) = m ? (__typeof__(init))(void*)GetProcAddress(m, "InitSecurityInterfaceW") : NULL;
  PSecurityFunctionTableW f = init ? init() : NULL;
  if (!f) cy_raise(CY_E_OS, NULL, "TLS: this system has no SChannel");
  __atomic_store_n(&api, f, __ATOMIC_RELEASE);
}
static CY_COLD CY_NORET void fail(Tls* t, SECURITY_STATUS s) {
  char text[80];
  const char* why;
  switch ((u32)s) {
    case (u32)SEC_E_UNTRUSTED_ROOT: why = "the certificate is not signed by an authority that this system trusts"; break;
    case (u32)SEC_E_WRONG_PRINCIPAL: why = "the certificate was made out to another host"; break;
    case (u32)SEC_E_CERT_EXPIRED: why = "the certificate has expired or is not valid yet"; break;
    case 0x800B010Cu: why = "the certificate has been revoked"; break;
    case (u32)SEC_E_CERT_UNKNOWN: why = "the certificate cannot be used"; break;
    case (u32)SEC_E_ALGORITHM_MISMATCH: case (u32)SEC_E_UNSUPPORTED_FUNCTION: why = "the server supports no protocol or cipher that this system accepts"; break;
    case (u32)SEC_E_ILLEGAL_MESSAGE: why = "the server refused the handshake"; break;
    case (u32)SEC_E_INVALID_TOKEN: case (u32)SEC_E_MESSAGE_ALTERED: case (u32)SEC_E_DECRYPT_FAILURE: why = "the server does not speak TLS, or the data was damaged"; break;
    default: snprintf(text, sizeof text, "the connection failed (error 0x%08x)", (unsigned)s); why = text;
  }
  refuse(t, why);
}
/* Runs until the handshake is complete. Also continues it for messages that arrive later (new keys and tickets of TLS 1.3). */
static void handshake(Tls* t) {
  DWORD flags = ISC_REQ_USE_SUPPLIED_CREDS | ISC_REQ_ALLOCATE_MEMORY | ISC_REQ_CONFIDENTIALITY | ISC_REQ_REPLAY_DETECT | ISC_REQ_SEQUENCE_DETECT | ISC_REQ_STREAM;
  if (!t->verify) flags |= ISC_REQ_MANUAL_CRED_VALIDATION;
  for (;;) {
    bool first = !t->have_ctx;
    if (!first && t->in.at == t->in.len && !receive(t)) refuse(t, "the server closed the connection during the handshake");
    SecBuffer in[2] = { { (unsigned long)(t->in.len - t->in.at), SECBUFFER_TOKEN, t->in.p + t->in.at }, { 0, SECBUFFER_EMPTY, NULL } };
    SecBuffer out[1] = { { 0, SECBUFFER_TOKEN, NULL } };
    SecBufferDesc ind = { SECBUFFER_VERSION, 2, in }, outd = { SECBUFFER_VERSION, 1, out };
    DWORD got = 0;
    SECURITY_STATUS s = api->InitializeSecurityContextW(&t->cred, first ? NULL : &t->ctx, t->name, flags, 0, 0, first ? NULL : &ind, 0,
                                                        first ? &t->ctx : NULL, &outd, &got, NULL);
    if (first && (s == SEC_E_OK || s == SEC_I_CONTINUE_NEEDED)) t->have_ctx = true;
    if (s == SEC_E_INCOMPLETE_MESSAGE) {
      if (!receive(t)) refuse(t, "the server closed the connection during the handshake");
      continue;
    }
    if (out[0].pvBuffer) { /* also when the handshake fails: the alert says why */
      CyListU8* l = bytes(out[0].pvBuffer, out[0].cbBuffer);
      api->FreeContextBuffer(out[0].pvBuffer);
      if (s >= 0) cys_tcp_send(t->sock, l);
      else try_send(t, l);
    }
    if (!first) t->in.at = in[1].BufferType == SECBUFFER_EXTRA ? t->in.len - in[1].cbBuffer : t->in.len;
    if (s == SEC_E_OK) return;
    if (s == SEC_I_INCOMPLETE_CREDENTIALS) continue; /* the server would like a certificate from us; go on without */
    if (s != SEC_I_CONTINUE_NEEDED) fail(t, s);
  }
}
static void begin(Tls* t, bool verify) {
  load();
  t->verify = verify;
  int n = MultiByteToWideChar(CP_UTF8, 0, t->host, -1, NULL, 0);
  t->name = malloc((size_t)(n + 1) * sizeof(wchar_t));
  if (!t->name) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  MultiByteToWideChar(CP_UTF8, 0, t->host, -1, t->name, n);
  DWORD flags = SCH_USE_STRONG_CRYPTO | SCH_CRED_NO_DEFAULT_CREDS | (verify ? SCH_CRED_AUTO_CRED_VALIDATION : SCH_CRED_MANUAL_CRED_VALIDATION | SCH_CRED_NO_SERVERNAME_CHECK);
  TLS_PARAMETERS versions = { .grbitDisabledProtocols = (DWORD)~(SP_PROT_TLS1_2_CLIENT | SP_PROT_TLS1_3_CLIENT) };
  SCH_CREDENTIALS now = { .dwVersion = SCH_CREDENTIALS_VERSION, .dwFlags = flags, .cTlsParameters = 1, .pTlsParameters = &versions };
  SCHANNEL_CRED old = { .dwVersion = SCHANNEL_CRED_VERSION, .dwFlags = flags, .grbitEnabledProtocols = SP_PROT_TLS1_2_CLIENT };
  wchar_t package[] = UNISP_NAME_W;
  SECURITY_STATUS s = api->AcquireCredentialsHandleW(NULL, package, SECPKG_CRED_OUTBOUND, NULL, &now, NULL, NULL, &t->cred, NULL);
  if (s != SEC_E_OK) s = api->AcquireCredentialsHandleW(NULL, package, SECPKG_CRED_OUTBOUND, NULL, &old, NULL, NULL, &t->cred, NULL); /* before Windows 10 1809 */
  if (s != SEC_E_OK) fail(t, s);
  t->have_cred = true;
  handshake(t);
  s = api->QueryContextAttributesW(&t->ctx, SECPKG_ATTR_STREAM_SIZES, &t->sizes);
  if (s != SEC_E_OK) fail(t, s);
}
static void encrypt(Tls* t, const u8* p, size_t n) {
  Buf b = { 0 };
  size_t head = t->sizes.cbHeader, tail = t->sizes.cbTrailer, most = t->sizes.cbMaximumMessage;
  need(&b, n + (n / most + 1) * (head + tail));
  while (n) {
    size_t k = MIN(n, most);
    u8* d = b.p + b.len;
    memcpy(d + head, p, k);
    SecBuffer v[4] = { { (unsigned long)head, SECBUFFER_STREAM_HEADER, d }, { (unsigned long)k, SECBUFFER_DATA, d + head },
                       { (unsigned long)tail, SECBUFFER_STREAM_TRAILER, d + head + k }, { 0, SECBUFFER_EMPTY, NULL } };
    SecBufferDesc desc = { SECBUFFER_VERSION, 4, v };
    SECURITY_STATUS s = api->EncryptMessage(&t->ctx, 0, &desc, 0);
    if (s != SEC_E_OK) { free(b.p); fail(t, s); }
    b.len += v[0].cbBuffer + v[1].cbBuffer + v[2].cbBuffer;
    p += k;
    n -= k;
  }
  CyListU8* l = bytes(b.p, b.len);
  free(b.p);
  cys_tcp_send(t->sock, l);
}
static void decrypt(Tls* t) { /* until there is something in t->plain or the stream has ended */
  while (t->plain.at == t->plain.len && !t->ended) {
    if (t->in.at == t->in.len && !receive(t)) refuse(t, "the connection was cut");
    SecBuffer v[4] = { { (unsigned long)(t->in.len - t->in.at), SECBUFFER_DATA, t->in.p + t->in.at }, { 0, SECBUFFER_EMPTY, NULL },
                       { 0, SECBUFFER_EMPTY, NULL }, { 0, SECBUFFER_EMPTY, NULL } };
    SecBufferDesc desc = { SECBUFFER_VERSION, 4, v };
    SECURITY_STATUS s = api->DecryptMessage(&t->ctx, &desc, 0, NULL);
    if (s == SEC_E_INCOMPLETE_MESSAGE) {
      if (!receive(t)) refuse(t, "the connection was cut");
      continue;
    }
    if (s != SEC_E_OK && s != SEC_I_CONTEXT_EXPIRED && s != SEC_I_RENEGOTIATE) fail(t, s);
    size_t extra = 0;
    for (int i = 1; i < 4; i++) {
      if (v[i].BufferType == SECBUFFER_DATA) put(&t->plain, v[i].pvBuffer, v[i].cbBuffer);
      if (v[i].BufferType == SECBUFFER_EXTRA) extra = v[i].cbBuffer;
    }
    t->in.at = t->in.len - extra;
    if (s == SEC_I_CONTEXT_EXPIRED) t->ended = true;
    if (s == SEC_I_RENEGOTIATE) handshake(t);
  }
}
static void finish(Tls* t) {
  if (t->ready) {
    DWORD what = SCHANNEL_SHUTDOWN;
    SecBuffer b = { sizeof what, SECBUFFER_TOKEN, &what }, out = { 0, SECBUFFER_TOKEN, NULL };
    SecBufferDesc d = { SECBUFFER_VERSION, 1, &b }, od = { SECBUFFER_VERSION, 1, &out };
    DWORD got;
    api->ApplyControlToken(&t->ctx, &d);
    SECURITY_STATUS s = api->InitializeSecurityContextW(&t->cred, &t->ctx, t->name, ISC_REQ_ALLOCATE_MEMORY | ISC_REQ_STREAM, 0, 0, NULL, 0, NULL, &od, &got, NULL);
    if (out.pvBuffer) {
      if (s >= 0) try_send(t, bytes(out.pvBuffer, out.cbBuffer));
      api->FreeContextBuffer(out.pvBuffer);
    }
  }
}
static void release(Tls* t) {
  if (t->have_ctx) api->DeleteSecurityContext(&t->ctx);
  if (t->have_cred) api->FreeCredentialsHandle(&t->cred);
  free(t->name);
}

#else
/* ------------------------------------------------------------------ OpenSSL */
#define FUNCTIONS(F) \
  F(const void*, TLS_client_method, (void)) F(void*, SSL_CTX_new, (const void*)) F(void, SSL_CTX_free, (void*)) \
  F(int, SSL_CTX_set_default_verify_paths, (void*)) F(void, SSL_CTX_set_verify, (void*, int, void*)) F(long, SSL_CTX_ctrl, (void*, int, long, void*)) \
  F(void*, SSL_new, (void*)) F(void, SSL_free, (void*)) F(long, SSL_ctrl, (void*, int, long, void*)) F(int, SSL_set1_host, (void*, const char*)) \
  F(void*, SSL_get0_param, (void*)) F(void, SSL_set_bio, (void*, void*, void*)) F(void, SSL_set_connect_state, (void*)) F(int, SSL_do_handshake, (void*)) \
  F(int, SSL_read, (void*, void*, int)) F(int, SSL_write, (void*, const void*, int)) F(int, SSL_get_error, (const void*, int)) \
  F(long, SSL_get_verify_result, (const void*)) F(int, SSL_shutdown, (void*))
#define CRYPTO_FUNCTIONS(F) \
  F(void*, BIO_new, (const void*)) F(const void*, BIO_s_mem, (void)) F(int, BIO_read, (void*, void*, int)) F(int, BIO_write, (void*, const void*, int)) \
  F(const char*, X509_verify_cert_error_string, (long)) F(int, X509_VERIFY_PARAM_set1_ip_asc, (void*, const char*)) \
  F(unsigned long, ERR_get_error, (void)) F(const char*, ERR_reason_error_string, (unsigned long)) F(void, ERR_clear_error, (void))
static struct {
#define D(r, n, a) r (*n) a;
  FUNCTIONS(D) CRYPTO_FUNCTIONS(D)
#undef D
} o;
static int loaded; /* 0 not tried, 1 somebody is at it, 2 ready, 3 missing */
static void load(void) {
  int was = 0;
  if (__atomic_compare_exchange_n(&loaded, &was, 1, false, __ATOMIC_ACQUIRE, __ATOMIC_ACQUIRE)) {
    static const char* const names[][2] = { { "libssl.so.3", "libcrypto.so.3" }, { "libssl.so.1.1", "libcrypto.so.1.1" },
      { "/opt/homebrew/opt/openssl@3/lib/libssl.3.dylib", "/opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib" },
      { "/usr/local/opt/openssl@3/lib/libssl.3.dylib", "/usr/local/opt/openssl@3/lib/libcrypto.3.dylib" } };
    bool ok = false;
    for (size_t i = 0; i < sizeof names / sizeof *names && !ok; i++) {
      void *crypto = dlopen(names[i][1], RTLD_NOW | RTLD_GLOBAL), *ssl = crypto ? dlopen(names[i][0], RTLD_NOW | RTLD_LOCAL) : NULL;
      if (!ssl) continue;
      ok = true;
#define L(r, n, a) if (ok) { *(void**)&o.n = dlsym(ssl, #n); ok = o.n != NULL; }
      FUNCTIONS(L)
#undef L
#define L(r, n, a) if (ok) { *(void**)&o.n = dlsym(crypto, #n); ok = o.n != NULL; }
      CRYPTO_FUNCTIONS(L)
#undef L
    }
    __atomic_store_n(&loaded, ok ? 2 : 3, __ATOMIC_RELEASE);
  }
  while (__atomic_load_n(&loaded, __ATOMIC_ACQUIRE) == 1) {}
  if (loaded == 3) cy_raise(CY_E_OS, NULL, "TLS: https needs OpenSSL (libssl 3 or 1.1), which this system does not have");
}
static CY_COLD CY_NORET void fail(Tls* t) {
  long v = o.SSL_get_verify_result(t->ssl);
  unsigned long e = o.ERR_get_error();
  const char* why = e ? o.ERR_reason_error_string(e) : NULL;
  o.ERR_clear_error();
  char text[300];
  if (v == 62 || v == 64) refuse(t, "the certificate was made out to another host");
  if (v == 10 || v == 9) refuse(t, "the certificate has expired or is not valid yet");
  if (v == 18 || v == 19 || v == 20 || v == 21) refuse(t, "the certificate is not signed by an authority that this system trusts");
  if (v) { snprintf(text, sizeof text, "the certificate cannot be used (%s)", o.X509_verify_cert_error_string(v)); refuse(t, text); }
  snprintf(text, sizeof text, "the connection failed (%s)", why ? why : "unknown reason");
  refuse(t, text);
}
static void flush(Tls* t) {
  char buf[16384];
  for (int n; (n = o.BIO_read(t->wr, buf, sizeof buf)) > 0;) send_raw(t, buf, (size_t)n);
}
static bool feed(Tls* t) {
  if (!receive(t)) return false;
  while (t->in.at < t->in.len) {
    int n = o.BIO_write(t->rd, t->in.p + t->in.at, (int)MIN(t->in.len - t->in.at, 1u << 30));
    if (n <= 0) cy_raise(CY_E_MEMORY, NULL, "out of memory");
    t->in.at += (size_t)n;
  }
  return true;
}
static void begin(Tls* t, bool verify) {
  load();
  o.ERR_clear_error();
  t->ctx = o.SSL_CTX_new(o.TLS_client_method());
  if (!t->ctx) refuse(t, "OpenSSL cannot be used");
  o.SSL_CTX_ctrl(t->ctx, 123, 0x0303, NULL); /* SSL_CTRL_SET_MIN_PROTO_VERSION: TLS 1.2 */
  if (verify) o.SSL_CTX_set_default_verify_paths(t->ctx);
  o.SSL_CTX_set_verify(t->ctx, verify ? 1 : 0, NULL);
  t->ssl = o.SSL_new(t->ctx);
  if (!t->ssl) refuse(t, "OpenSSL cannot be used");
  u8 addr[16];
  bool ip = inet_pton(AF_INET, t->host, addr) == 1 || inet_pton(AF_INET6, t->host, addr) == 1;
  if (!ip) o.SSL_ctrl(t->ssl, 55, 0, t->host); /* SSL_CTRL_SET_TLSEXT_HOSTNAME */
  if (verify && !(ip ? o.X509_VERIFY_PARAM_set1_ip_asc(o.SSL_get0_param(t->ssl), t->host) : o.SSL_set1_host(t->ssl, t->host)))
    refuse(t, "the host name cannot be checked");
  void *rd = o.BIO_new(o.BIO_s_mem()), *wr = o.BIO_new(o.BIO_s_mem());
  if (!rd || !wr) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  t->rd = rd;
  t->wr = wr;
  o.SSL_set_bio(t->ssl, rd, wr);
  o.SSL_set_connect_state(t->ssl);
  for (;;) {
    int r = o.SSL_do_handshake(t->ssl);
    int e = r == 1 ? 0 : o.SSL_get_error(t->ssl, r);
    flush(t);
    if (r == 1) return;
    if (e != 2 && e != 3) fail(t);
    if (e == 2 && !feed(t)) refuse(t, "the server closed the connection during the handshake");
  }
}
static void encrypt(Tls* t, const u8* p, size_t n) {
  while (n) {
    int k = o.SSL_write(t->ssl, p, (int)MIN(n, 1u << 18));
    if (k > 0) { p += k; n -= (size_t)k; flush(t); continue; }
    int e = o.SSL_get_error(t->ssl, k);
    flush(t);
    if (e != 2 && e != 3) fail(t);
    if (e == 2 && !feed(t)) refuse(t, "the connection was cut");
  }
}
static void decrypt(Tls* t) {
  while (t->plain.at == t->plain.len && !t->ended) {
    need(&t->plain, 65536);
    int k = o.SSL_read(t->ssl, t->plain.p + t->plain.len, 65536);
    if (k > 0) { t->plain.len += (size_t)k; return; }
    int e = o.SSL_get_error(t->ssl, k);
    flush(t);
    if (e == 6) t->ended = true; /* SSL_ERROR_ZERO_RETURN: close_notify */
    else if (e != 2 && e != 3) fail(t);
    else if (e == 2 && !feed(t)) refuse(t, "the connection was cut");
  }
}
static void finish(Tls* t) {
  if (!t->ready) return;
  o.ERR_clear_error();
  o.SSL_shutdown(t->ssl);
  char buf[4096];
  int n = o.BIO_read(t->wr, buf, sizeof buf);
  if (n > 0) try_send(t, bytes(buf, (size_t)n));
}
static void release(Tls* t) {
  if (t->ssl) o.SSL_free(t->ssl); /* with the BIOs */
  if (t->ctx) o.SSL_CTX_free(t->ctx);
}
#endif

/* ------------------------------------------------------------------ handles: slot | generation << 32 */
typedef struct Slot { Tls* t; u32 gen; bool busy, doomed; } Slot;
static Slot* slots;
static u32 nslots;
static int guard;
static void lock(void) { while (__atomic_exchange_n(&guard, 1, __ATOMIC_ACQUIRE)) {} }
static void unlock(void) { __atomic_store_n(&guard, 0, __ATOMIC_RELEASE); }

static void drop(Tls* t) {
  release(t);
  free(t->in.p);
  if (t->plain.p) memset(t->plain.p, 0, t->plain.cap);
  free(t->plain.p);
  free(t->host);
  free(t);
}
static Tls* take(i64 h) { /* the connection for one call */
  u32 i = (u32)h, gen = (u32)((u64)h >> 32);
  lock();
  Slot* s = i < nslots && slots[i].t && slots[i].gen == gen ? &slots[i] : NULL;
  bool busy = s && s->busy;
  Tls* t = s && !busy ? s->t : NULL;
  if (t) s->busy = true;
  unlock();
  if (!t) cy_raise(CY_E_OS, NULL, busy ? "another thread is using this TLS connection" : "the TLS connection is closed");
  return t;
}
static void give(i64 h) {
  lock();
  Slot* s = &slots[(u32)h];
  s->busy = false;
  Tls* t = s->doomed ? s->t : NULL;
  if (t) { s->t = NULL; s->gen++; s->doomed = false; }
  unlock();
  if (t) drop(t);
}

/* For a connection that nobody closes: forgets the keys without saying goodbye */
static void forget(i64 id) {
  u32 i = (u32)id, gen = (u32)((u64)id >> 32);
  lock();
  Slot* s = i < nslots && slots[i].t && slots[i].gen == gen && !slots[i].busy ? &slots[i] : NULL;
  Tls* t = s ? s->t : NULL;
  if (s) { s->t = NULL; s->gen++; s->doomed = false; }
  unlock();
  if (t) drop(t);
}
i64 cys_tls_connect(i64 sock, CyS host, bool verify) {
  Tls* t = calloc(1, sizeof *t);
  if (t) t->host = calloc(1, (size_t)cy_s_size(host) + 1);
  if (!t || !t->host) { free(t); cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
  memcpy(t->host, CY_S_DATA(host), (size_t)cy_s_size(host));
  t->sock = sock;
  CyHandler h;
  if (!CY_TRY(h)) { CyExc* e = h.exc; drop(t); cy_throw(e, 0); }
  begin(t, verify);
  CY_POP(h);
  t->ready = true;
  lock();
  u32 i = 0;
  while (i < nslots && slots[i].t) i++;
  if (i == nslots) {
    Slot* p = realloc(slots, (nslots * 2 + 8) * sizeof *p);
    if (!p) { unlock(); drop(t); cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
    memset(p + nslots, 0, (nslots + 8) * sizeof *p);
    slots = p;
    nslots = nslots * 2 + 8;
  }
  slots[i].t = t;
  slots[i].busy = slots[i].doomed = false;
  i64 r = (i64)((u64)slots[i].gen << 32 | i);
  unlock();
  cy_slot_tls(sock, r, forget);
  return r;
}
void cys_tls_send(i64 id, CyListU8* data) {
  Tls* t = take(id);
  CyHandler h;
  if (!CY_TRY(h)) { CyExc* e = h.exc; give(id); cy_throw(e, 0); }
  if (CY_LEN(data)) encrypt(t, data->data, (size_t)CY_LEN(data));
  CY_POP(h);
  give(id);
}
CyListU8* cys_tls_recv(i64 id, i64 max) {
  if (max <= 0) cy_raise(CY_E_VALUE, NULL, "the size to receive must be positive");
  Tls* t = take(id);
  CyHandler h;
  if (!CY_TRY(h)) { CyExc* e = h.exc; give(id); cy_throw(e, 0); }
  decrypt(t);
  size_t n = MIN((size_t)max, t->plain.len - t->plain.at);
  CyListU8* l = bytes(t->plain.p + t->plain.at, n);
  t->plain.at += n;
  CY_POP(h);
  give(id);
  return l;
}
void cys_tls_close(i64 id) {
  u32 i = (u32)id, gen = (u32)((u64)id >> 32);
  lock();
  Slot* s = i < nslots && slots[i].t && slots[i].gen == gen ? &slots[i] : NULL;
  bool mine = s && !s->busy;
  if (mine) s->busy = true;
  if (s) s->doomed = true;
  Tls* t = mine ? s->t : NULL;
  unlock();
  if (!mine) return;
  finish(t);
  give(id);
}
