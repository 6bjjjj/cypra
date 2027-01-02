/* Cypra runtime: standard streams, files, and the operating system services behind the standard library
   (cys_* functions, documented in os_api.md). Everything here needs only kernel32 / libc at link time. */
#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include "internal.h"
#include <stdio.h>
#include <stdlib.h>
#if defined(__x86_64__) || defined(__i386__)
#include <cpuid.h>
#endif
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <signal.h>
#include <windows.h>
#include <mstcpip.h>
#include <winioctl.h>
#include <time.h>
#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 2
#endif
/* missing from the mingw headers */
WINBASEAPI BOOL WINAPI SystemTimeToTzSpecificLocalTimeEx(const void* zone, const SYSTEMTIME* utc, SYSTEMTIME* local);
typedef HANDLE Fd;
typedef const wchar_t* OsPath;
#define NO_FD INVALID_HANDLE_VALUE
#define os_error() ((u32)GetLastError())
#define E_ISDIR ERROR_DIRECTORY_NOT_SUPPORTED
#define E_INVAL ERROR_INVALID_PARAMETER
#define E_NOMEM ERROR_NOT_ENOUGH_MEMORY
#else
#include <arpa/inet.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <spawn.h>
#include <termios.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#if defined(__linux__)
#include <sys/random.h>
#endif
extern char** environ;
typedef int Fd;
typedef const char* OsPath;
#define NO_FD (-1)
#define os_error() ((u32)errno)
#define E_ISDIR EISDIR
#define E_INVAL EINVAL
#define E_NOMEM ENOMEM
#endif

extern void* cy_alloc_final(size_t size, u32 tid); /* gc.c: cy_alloc for types with a finalizer */
#ifdef CY_GC_STRESS /* for tests: a collection before every allocation of this file */
static inline void* stress_alloc(size_t size, u32 tid) { cy_gc_collect(); return cy_alloc(size, tid); }
static inline void* stress_alloc_final(size_t size, u32 tid) { cy_gc_collect(); return cy_alloc_final(size, tid); }
#define cy_alloc stress_alloc
#define cy_alloc_final stress_alloc_final
#endif

enum { IO_CAP = 1 << 16 };
/* Keeps a GC object reachable up to this point although only pointers taken from it are still in use. */
#define KEEP(p) __asm__ volatile("" : : "r"(p))
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

/* ------------------------------------------------------------------ locks */

#ifndef CY_MT
typedef struct Lock { char unused; } Lock;
#define LOCK_INIT { 0 }
#define lock(l) ((void)(l))
#define try_lock(l) ((void)(l), true)
#define unlock(l) ((void)(l))
#elif defined(_WIN32)
typedef SRWLOCK Lock;
#define LOCK_INIT SRWLOCK_INIT
#define lock(l) AcquireSRWLockExclusive(l)
#define try_lock(l) TryAcquireSRWLockExclusive(l)
#define unlock(l) ReleaseSRWLockExclusive(l)
#else
typedef pthread_mutex_t Lock;
#define LOCK_INIT PTHREAD_MUTEX_INITIALIZER
#define lock(l) pthread_mutex_lock(l)
#define try_lock(l) (pthread_mutex_trylock(l) == 0)
#define unlock(l) pthread_mutex_unlock(l)
#endif
/* Runs a statement that allocates GC memory while l is held: a MemoryError must not leave the lock taken for ever. */
#ifdef CY_MT
#define GUARDED(l, statement) do { \
    CyHandler h_; \
    if (!CY_TRY(h_)) { unlock(l); cy_throw(h_.exc, NULL); } \
    statement; \
    CY_POP(h_); \
  } while (0)
#else
#define GUARDED(l, statement) do { statement; } while (0)
#endif

/* ------------------------------------------------------------------ errors */

/* Python's wording, number and class for the usual errors, so that messages do not depend on the platform or its language. */
typedef struct Failure { int number; CyExcKind kind; const char* text; } Failure;
#ifndef _WIN32
static CY_COLD void error_words(int e, char to[256]) { /* strerror() may write all its answers into one place */
#ifdef __GLIBC__
  const char* s = strerror_r(e, to, 256);
  if (s != to) snprintf(to, 256, "%s", s);
#else
  if (strerror_r(e, to, 256)) snprintf(to, 256, "Unknown error %d", e);
#endif
}
#endif
static CY_COLD Failure failure(u32 e, char buf[256]) {
#ifdef _WIN32
  static const struct { u32 code; Failure f; } known[] = {
    { ERROR_FILE_NOT_FOUND, { 2, CY_E_FILENOTFOUND, "No such file or directory" } }, { ERROR_PATH_NOT_FOUND, { 2, CY_E_FILENOTFOUND, "No such file or directory" } },
    { ERROR_BAD_NETPATH, { 2, CY_E_FILENOTFOUND, "No such file or directory" } }, { ERROR_BAD_NET_NAME, { 2, CY_E_FILENOTFOUND, "No such file or directory" } },
    { ERROR_ACCESS_DENIED, { 13, CY_E_PERMISSION, "Permission denied" } }, { ERROR_FILE_EXISTS, { 17, CY_E_EXISTS, "File exists" } },
    { ERROR_ALREADY_EXISTS, { 17, CY_E_EXISTS, "File exists" } }, { ERROR_DIR_NOT_EMPTY, { 41, CY_E_OS, "Directory not empty" } },
    { ERROR_DIRECTORY, { 20, CY_E_NOTDIR, "Not a directory" } }, { E_ISDIR, { 13, CY_E_PERMISSION, "Permission denied" } }, { ERROR_NOT_SAME_DEVICE, { 18, CY_E_OS, "Invalid cross-device link" } }, { E_INVAL, { 22, CY_E_OS, "Invalid argument" } },
    { ERROR_INVALID_NAME, { 22, CY_E_OS, "Invalid file name" } }, { ERROR_DISK_FULL, { 28, CY_E_OS, "No space left on device" } },
    { ERROR_HANDLE_DISK_FULL, { 28, CY_E_OS, "No space left on device" } }, { ERROR_TOO_MANY_OPEN_FILES, { 24, CY_E_OS, "Too many open files" } },
    { ERROR_SHARING_VIOLATION, { 13, CY_E_PERMISSION, "The file is being used by another process" } }, { ERROR_BROKEN_PIPE, { 32, CY_E_PIPE, "Broken pipe" } },
    { ERROR_NO_DATA, { 32, CY_E_PIPE, "Broken pipe" } }, { ERROR_BAD_EXE_FORMAT, { 8, CY_E_OS, "Exec format error" } },
    { WSAECONNREFUSED, { WSAECONNREFUSED, CY_E_REFUSED, "Connection refused" } }, { WSAETIMEDOUT, { WSAETIMEDOUT, CY_E_TIMEOUT, "Connection timed out" } },
    { WSAECONNRESET, { WSAECONNRESET, CY_E_RESET, "Connection reset by peer" } }, { WSAECONNABORTED, { WSAECONNABORTED, CY_E_RESET, "Connection aborted" } },
    { WSAEADDRINUSE, { WSAEADDRINUSE, CY_E_OS, "Address already in use" } }, { WSAEADDRNOTAVAIL, { WSAEADDRNOTAVAIL, CY_E_OS, "Cannot assign requested address" } },
    { WSAEACCES, { 13, CY_E_PERMISSION, "Permission denied" } }, { WSAENETUNREACH, { WSAENETUNREACH, CY_E_OS, "Network is unreachable" } },
    { WSAEHOSTUNREACH, { WSAEHOSTUNREACH, CY_E_OS, "No route to host" } }, { WSAENOTCONN, { WSAENOTCONN, CY_E_OS, "Socket is not connected" } },
    { WSAHOST_NOT_FOUND, { WSAHOST_NOT_FOUND, CY_E_OS, "Name or service not known" } }, { WSANO_DATA, { WSANO_DATA, CY_E_OS, "Name or service not known" } },
  };
  for (size_t i = 0; i < sizeof known / sizeof *known; i++) if (known[i].code == e) return known[i].f;
  wchar_t w[200];
  DWORD flags = FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS;
  DWORD n = FormatMessageW(flags, NULL, e, MAKELANGID(LANG_ENGLISH, SUBLANG_ENGLISH_US), w, 200, NULL);
  if (!n) n = FormatMessageW(flags, NULL, e, 0, w, 200, NULL);
  while (n && (w[n - 1] <= ' ' || w[n - 1] == '.')) n--;
  int m = WideCharToMultiByte(CP_UTF8, 0, w, (int)n, buf, 255, NULL, NULL);
  if (m <= 0) snprintf(buf, 256, "OS error %u", (unsigned)e); else buf[m] = 0;
  /* The numbers of CPython (PC/errmap.h): those of sockets are kept, some mean the same as one of C, and all others are 22 */
  if (e >= 10000 && e < 12000) {
    const bool c = e == WSAEINTR || e == WSAEBADF || e == WSAEACCES || e == WSAEFAULT || e == WSAEINVAL || e == WSAEMFILE;
    return (Failure){ (int)(c ? e - 10000 : e), CY_E_OS, buf };
  }
  static const struct { u32 first, last; int number; CyExcKind kind; } same[] = {
    { 15, 15, 2, CY_E_FILENOTFOUND }, { 18, 18, 2, CY_E_FILENOTFOUND }, { 161, 161, 2, CY_E_FILENOTFOUND }, { 206, 206, 2, CY_E_FILENOTFOUND }, { 10, 10, 7, CY_E_OS },
    { 11, 11, 8, CY_E_OS }, { 188, 202, 8, CY_E_OS }, { 6, 6, 9, CY_E_OS }, { 114, 114, 9, CY_E_OS }, { 130, 130, 9, CY_E_OS }, { 128, 129, 10, CY_E_OS },
    { 89, 89, 11, CY_E_OS }, { 164, 164, 11, CY_E_OS }, { 215, 215, 11, CY_E_OS }, { 7, 9, 12, CY_E_OS }, { 1816, 1816, 12, CY_E_OS }, { 16, 16, 13, CY_E_PERMISSION },
    { 19, 36, 13, CY_E_PERMISSION }, { 65, 65, 13, CY_E_PERMISSION }, { 82, 83, 13, CY_E_PERMISSION }, { 108, 108, 13, CY_E_PERMISSION }, { 132, 132, 13, CY_E_PERMISSION },
    { 158, 158, 13, CY_E_PERMISSION }, { 167, 167, 13, CY_E_PERMISSION }, { 1113, 1113, 42, CY_E_OS },
  };
  for (size_t i = 0; i < sizeof same / sizeof *same; i++) if (e >= same[i].first && e <= same[i].last) return (Failure){ same[i].number, same[i].kind, buf };
  return (Failure){ 22, CY_E_OS, buf };
#else
  static const struct { int code; CyExcKind kind; } known[] = {
    { ENOENT, CY_E_FILENOTFOUND }, { EACCES, CY_E_PERMISSION }, { EPERM, CY_E_PERMISSION }, { EEXIST, CY_E_EXISTS }, { EISDIR, CY_E_ISDIR }, { ENOTDIR, CY_E_NOTDIR },
    { ECONNREFUSED, CY_E_REFUSED }, { ECONNRESET, CY_E_RESET }, { ECONNABORTED, CY_E_RESET }, { EPIPE, CY_E_PIPE }, { ETIMEDOUT, CY_E_TIMEOUT },
  };
  error_words((int)e, buf);
  for (size_t i = 0; i < sizeof known / sizeof *known; i++) if (known[i].code == (int)e) return (Failure){ (int)e, known[i].kind, buf };
  return (Failure){ (int)e, CY_E_OS, buf };
#endif
}
static CY_COLD const char* error_text(u32 e, char buf[256]) { return failure(e, buf).text; }
static bool is_missing(u32 e) {
#ifdef _WIN32
  return e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND || e == ERROR_BAD_NETPATH || e == ERROR_BAD_NET_NAME;
#else
  return e == ENOENT;
#endif
}
static CY_COLD CY_NORET void fail_memory(void) { cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
/* Python shows the repr of a name: 'folder\\a.txt', "it's". Names that are longer than a path can be are cut, but never inside of a character. */
static const char* quoted(CyS path) {
  CySB sb;
  cy_sb_init(&sb);
  i64 n = MIN(cy_s_size(path), 4096);
  while (n < cy_s_size(path) && n > 0 && (CY_S_DATA(path)[n] & 0xC0) == 0x80) n--;
  cy_sb_repr(&sb, n < cy_s_size(path) ? cy_str_new(CY_S_DATA(path), n) : path);
  return cy_cstr(cy_sb_finish(&sb));
}
static CY_COLD CY_NORET void fail_path(u32 e, CyS path, const CyLoc* loc) {
  char buf[256];
  if (e == E_NOMEM) fail_memory();
  Failure f = failure(e, buf);
  cy_raise(f.kind, loc, "[Errno %d] %s: %s", f.number, f.text, quoted(path));
}
/* rename(), link(): Python names both */
static CY_COLD CY_NORET void fail_paths(u32 e, CyS from, CyS to) {
  char buf[256];
  if (e == E_NOMEM) fail_memory();
  Failure f = failure(e, buf);
  cy_raise(f.kind, NULL, "[Errno %d] %s: %s -> %s", f.number, f.text, quoted(from), quoted(to));
}
static CY_COLD CY_NORET void fail_os(u32 e, const CyLoc* loc) {
  char buf[256];
  if (e == E_NOMEM) fail_memory();
  Failure f = failure(e, buf);
  cy_raise(f.kind, loc, "[Errno %d] %s", f.number, f.text);
}

static void warn(const char* what, u32 e) {
  char text[256], line[1024];
  int n = snprintf(line, sizeof line, "cypra: cannot write %s: %s\n", what, error_text(e, text));
  n = MIN(n, (int)sizeof line - 1);
#ifdef _WIN32
  DWORD done;
  WriteFile(GetStdHandle(STD_ERROR_HANDLE), line, (DWORD)n, &done, NULL);
#else
  if (write(2, line, (size_t)n) < 0) return;
#endif
}

/* ------------------------------------------------------------------ strings and lists */

/* A function of the standard library that returns a text: the compiler expects a CyR (see text.h) under the plain name. */
#define CYS_TEXT_FN(name, params, args) \
  static CyS name##_text params; CyR name params { return cy_r(name##_text args); } static CyS name##_text params

/* Memory for the bytes of a text of up to len bytes; the caller fills it and calls text_finish(). */
static char* text_alloc(i64 len) { return (char*)cy_alloc(sizeof(CyObj) + (size_t)(len ? len : 1), CY_T_BYTES) + sizeof(CyObj); }
/* Bytes of the character at s, n > 0 of which exist. Negative when it is broken: that many bytes, up to where the damage
   starts, become one U+FFFD (the same rule as in cy_str_new_lossy). */
static inline int seq_len(const u8* s, i64 n) {
  u8 c = s[0];
  if (c < 0x80) return 1;
  int len = c < 0xC2 || c > 0xF4 ? 0 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
  u8 lo = c == 0xE0 ? 0xA0 : c == 0xF0 ? 0x90 : 0x80, hi = c == 0xED ? 0x9F : c == 0xF4 ? 0x8F : 0xBF;
  if (!len || n < 2 || s[1] < lo || s[1] > hi) return -1;
  for (int k = 2; k < len; k++) if (k >= n || (s[k] & 0xC0) != 0x80) return -k;
  return len;
}
/* A state machine that checks UTF-8 in one shift per byte: the entry of a byte holds the next state of every state, 6 bits
   each, and a state is the position of its 6 bits. BAD is 0 and leads only to itself. */
enum { BAD = 0, START = 6, MORE1 = 12, MORE2 = 18, MORE3 = 24, AFTER_E0 = 30, AFTER_ED = 36, AFTER_F0 = 42, AFTER_F4 = 48 };
#define ON(state, next) ((u64)(next) << (state))
#define CONTINUATION ON(MORE1, START) | ON(MORE2, MORE1) | ON(MORE3, MORE2)
static const u64 utf8_next[256] = {
  [0x00 ... 0x7F] = ON(START, START),
  [0x80 ... 0x8F] = CONTINUATION | ON(AFTER_ED, MORE1) | ON(AFTER_F4, MORE2),
  [0x90 ... 0x9F] = CONTINUATION | ON(AFTER_ED, MORE1) | ON(AFTER_F0, MORE2),
  [0xA0 ... 0xBF] = CONTINUATION | ON(AFTER_E0, MORE1) | ON(AFTER_F0, MORE2),
  [0xC2 ... 0xDF] = ON(START, MORE1),
  [0xE0] = ON(START, AFTER_E0), [0xE1 ... 0xEC] = ON(START, MORE2), [0xED] = ON(START, AFTER_ED), [0xEE ... 0xEF] = ON(START, MORE2),
  [0xF0] = ON(START, AFTER_F0), [0xF1 ... 0xF3] = ON(START, MORE3), [0xF4] = ON(START, AFTER_F4)
};
/* Checks UTF-8 and counts the continuation bytes. */
static bool utf8_check(const char* data, i64 n, i64* conts) {
  const u64 ones = 0x0101010101010101u, high = ones << 7;
  const u8* s = (const u8*)data;
  u64 state = START, w[4];
  i64 i = 0, extra = 0; /* continuation bytes */
  while (n - i >= 8) {
    memcpy(w, s + i, 8);
    if (!(w[0] & high) && state == START) {
      for (i += 8; n - i >= 32; i += 32) {
        memcpy(w, s + i, 32);
        if ((w[0] | w[1] | w[2] | w[3]) & high) break;
      }
      continue;
    }
    for (int k = 0; k < 8; k++) state = utf8_next[s[i + k]] >> state & 63;
    if (state == BAD) return false;
    extra += (i64)((w[0] >> 7 & ~(w[0] >> 6) & ones) * ones >> 56);
    i += 8;
  }
  for (; i < n; i++) {
    state = utf8_next[s[i]] >> state & 63;
    extra += (s[i] & 0xC0) == 0x80;
  }
  *conts = extra;
  return state == START;
}
/* Turns "\r\n" and a lone "\r" into "\n" in place and returns the new length. */
static i64 fix_newlines(char* s, i64 n) {
  char *end = s + n, *in = memchr(s, '\r', (size_t)n), *to = in;
  while (in) {
    char* next = in + 1 < end ? memchr(in + 1, '\r', (size_t)(end - in - 1)) : NULL;
    if (in + 1 < end && in[1] == '\n') in++; else *in = '\n';
    size_t run = (size_t)((next ? next : end) - in);
    memmove(to, in, run);
    to += run;
    in = next;
    n = to - s;
  }
  return n;
}
/* What happens to the bytes of a file on their way to a string. Broken UTF-8 becomes U+FFFD, unless one of the last two is set. */
enum { NEWLINES = 1, REFUSE = 2, LEAVE_OUT = 4 };
static CY_COLD CY_NORET void fail_utf8(const char* p, i64 n) {
  i64 i = 0;
  for (int k; i < n && (k = seq_len((const u8*)p + i, n - i)) > 0;) i += k;
  const u8 c = (u8)p[i];
  const char* why = c < 0xC2 || c > 0xF4 ? "invalid start byte" : i - seq_len((const u8*)p + i, n - i) >= n ? "unexpected end of data" : "invalid continuation byte";
  cy_raise(CY_E_UNICODE, NULL, "'utf-8' codec can't decode byte 0x%02x in position %lld: %s", c, (long long)i, why);
}
/* The text of len bytes in memory from text_alloc() that came from outside */
static CyS text_finish(char* p, i64 len, int how) {
  i64 conts;
  if (how & NEWLINES && len) len = fix_newlines(p, len);
  if (!utf8_check(p, len, &conts)) {
    if (how & REFUSE) fail_utf8(p, len);
    if (!(how & LEAVE_OUT)) return cy_str_new_lossy(p, len);
    i64 to = 0;
    for (i64 i = 0; i < len;) {
      int k = seq_len((const u8*)p + i, len - i);
      if (k > 0) { memmove(p + to, p + i, (size_t)k); to += k; }
      i += k < 0 ? -k : k;
    }
    len = to;
    utf8_check(p, len, &conts);
  }
  return cy_str_owned(p, len, conts);
}
static CyS text_new(const char* p, i64 n, int how) {
  char few[16], *d = n <= 15 ? few : text_alloc(n);
  memcpy(d, p, (size_t)n);
  return text_finish(d, n, how);
}
static CyListStr* list_str_new(void) { return cy_alloc(sizeof(CyListStr), CY_T_LIST_STR); }
static void list_str_push(CyListStr* l, CyS s) {
  i64 n = CY_LEN(l), cap = CY_CAP(l);
  if (n == cap) {
    cap = cap ? cap * 2 : 8;
    size_t size = 8 + (size_t)cap * sizeof(CyS);
    char* buf = n ? cy_grow((char*)l->data - 8, 8 + (size_t)n * sizeof(CyS), size) : cy_alloc(size, CY_T_BUF_STR);
    l->data = (CyS*)(void*)(buf + 8);
    CY_SET_CAP(l, cap);
  }
  l->data[n] = s;
  CY_SET_LEN(l, n + 1);
}
/* buf is a CY_T_BUF_U8 object whose payload holds cap bytes */
static CyListU8* list_u8_wrap(char* buf, i64 len, i64 cap) {
  CyListU8* l = cy_alloc(sizeof(CyListU8), CY_T_LIST_U8);
  l->data = cap ? (u8*)buf + 8 : NULL;
  CY_SET_LEN(l, len);
  CY_SET_CAP(l, cap);
  return l;
}
static CyListU8* list_u8_new(const char* p, i64 n) {
  if (!n) return cy_alloc(sizeof(CyListU8), CY_T_LIST_U8);
  char* buf = cy_alloc(8 + (size_t)n, CY_T_BUF_U8);
  memcpy(buf + 8, p, (size_t)n);
  return list_u8_wrap(buf, n, n);
}
static void no_nul(CyS s) {
  if (memchr(CY_S_DATA(s), 0, (size_t)cy_s_size(s))) cy_raise(CY_E_VALUE, NULL, "embedded null character");
}

#ifdef _WIN32
/* UTF-16 copy with a terminator, in GC memory: found by the conservative stack scan while in use, never freed by hand. */
static wchar_t* widen_n(const char* s, i64 n, i64 extra) {
  if (n > INT32_MAX) fail_memory();
  wchar_t* w = (wchar_t*)((char*)cy_alloc(8 + ((size_t)(n + extra) + 1) * sizeof(wchar_t), CY_T_BYTES) + 8);
  if (n) MultiByteToWideChar(CP_UTF8, 0, s, (int)n, w, (int)n);
  return w;
}
static wchar_t* widen(CyS s) { no_nul(s); return widen_n(CY_S_DATA(s), cy_s_size(s), 0); }
static CyS narrow(const wchar_t* w, i64 n) {
  if (n <= 0) return CY_S_EMPTY;
  int size = WideCharToMultiByte(CP_UTF8, 0, w, (int)n, NULL, 0, NULL, NULL);
  char* p = text_alloc(size);
  WideCharToMultiByte(CP_UTF8, 0, w, (int)n, p, size, NULL, NULL);
  return text_finish(p, size, 0);
}
static wchar_t* full_path(const wchar_t* w, i64* len) {
  DWORD cap = 0, n = GetFullPathNameW(w, 0, NULL, NULL);
  wchar_t* full = NULL;
  while (n > cap) {
    cap = n;
    full = (wchar_t*)((char*)cy_alloc(8 + ((size_t)cap + 8) * sizeof(wchar_t), CY_T_BYTES) + 8);
    n = GetFullPathNameW(w, cap, full, NULL);
  }
  *len = n;
  return n ? full : NULL;
}
static wchar_t* os_path(CyS path) {
  wchar_t* w = widen(path);
  const char* d = CY_S_DATA(path);
  bool rooted = cy_s_size(path) > 1 && (d[1] == ':' || d[0] == '\\' || d[0] == '/');
  i64 most = cy_s_size(path) + (rooted ? 0 : (i64)GetCurrentDirectoryW(0, NULL));
  if (most < 240 || !wcsncmp(w, L"\\\\?\\", 4) || !wcsncmp(w, L"\\\\.\\", 4)) return w;
  i64 n; /* beyond MAX_PATH only the \\?\ form works, and it must be absolute */
  wchar_t* full = full_path(w, &n);
  if (!full) return w;
  bool unc = full[0] == '\\' && full[1] == '\\';
  wchar_t* out = widen_n(NULL, 0, n + 8);
  wcscpy(out, unc ? L"\\\\?\\UNC\\" : L"\\\\?\\");
  wcscat(out, full + (unc ? 2 : 0));
  return out;
}
#else
static const char* os_path(CyS path) { no_nul(path); return cy_cstr(path); }
#endif

/* ------------------------------------------------------------------ signals */

/* Ctrl+C, SIGTERM and the like. The handler only notes what has arrived; the main thread answers it at the next place where it waits, and Ctrl+C also in the slow path of the
   allocator: it raises KeyboardInterrupt, or calls the function that signal.signal() was given. So `except KeyboardInterrupt:`, `finally:` and `with` work.
   A loop that only calculates never looks. When nobody has answered after two seconds, or the same signal comes again before that, the program ends at once. */
enum { PATIENCE_MS = 2000, PATIENCE_MOST = 15000, TICK_MS = 50, SIGNALS = 32 };
/* On a busy computer two seconds may be little work: a main thread that did run, but for less than half of the time, gets longer; one that did not run at all hangs in code of others,
   or got no time. `ran`: its processor time since then */
static bool patience_over(i64 ms, i64 ran) { return ms >= PATIENCE_MOST || (ran < TICK_MS ? ms >= PATIENCE_MS * 5 / 2 : ms >= PATIENCE_MS && ran >= PATIENCE_MS / 2); }
u32 cy_signals;
static const void* main_thread; /* its cy_th */
static bool signals_over;
static u8 signal_uses[SIGNALS]; /* 0 the usual, 1 ignored, 2 a function; the main thread writes it */
static int signal_use(int n) { return __atomic_load_n(&signal_uses[n], __ATOMIC_RELAXED); }
static CyClosure* signal_call;  /* def call(number), of the module signal, which keeps it reachable */

bool cy_on_main(void) { return (const void*)&cy_th == main_thread; }
bool cy_signal_here(void) { return cy_on_main() && !cy_th.fiber && !cy_th.chunk && !signals_over; } /* a part of a shared loop (cores_rt.h) is never left like that */
static bool signals_wait(void) { return __atomic_load_n(&cy_signals, __ATOMIC_RELAXED) && cy_on_main() && !signals_over; }
/* What was printed and still lies in the buffer. The thread that writes it may be stopped anywhere. */
#ifdef _WIN32
#ifndef SIGBREAK
#define SIGBREAK 21
#endif
#define INTERRUPTED 0xC000013A /* STATUS_CONTROL_C_EXIT */
static HANDLE signal_event, main_handle;
static u32 main_reads;          /* the main thread reads from a pipe */
static SOCKET main_socket = INVALID_SOCKET; /* ... or waits for this socket */
static void main_wake(void) {
  if (__atomic_load_n(&main_reads, __ATOMIC_RELAXED)) CancelSynchronousIo(main_handle);
  SOCKET s = __atomic_load_n(&main_socket, __ATOMIC_RELAXED);
  if (s != INVALID_SOCKET) CancelIoEx((HANDLE)s, NULL);
}
static CY_NORET void signal_end(void) { /* ends the program as if it knew nothing of signals */
  SuspendThread(main_handle);
  cy_out_rescue();
  TerminateProcess(GetCurrentProcess(), INTERRUPTED);
  ExitThread(1);
}
static i64 now_ms(void);
static i64 main_ran(void) {
  FILETIME a, b, k, u;
  if (!GetThreadTimes(main_handle, &a, &b, &k, &u)) return 0;
  return (i64)(((u64)k.dwHighDateTime << 32 | k.dwLowDateTime) + ((u64)u.dwHighDateTime << 32 | u.dwLowDateTime)) / 10000;
}
/* Wakes the main thread until it has answered; when it does not, the program ends. */
static bool signal_watch(u32 bit) {
  const i64 begin = now_ms(), ran = main_ran();
  do {
    main_wake();
    Sleep(20);
    if (!(__atomic_load_n(&cy_signals, __ATOMIC_ACQUIRE) & bit)) return true;
  } while (!patience_over(now_ms() - begin, main_ran() - ran));
  return false;
}
static DWORD WINAPI signal_watcher(void* bit) {
  if (!signal_watch((u32)(uintptr_t)bit)) signal_end();
  return 0;
}
/* Windows calls this on a thread of its own, but the next event only when it has returned. After the window was closed the program ends when it returns. */
static BOOL WINAPI on_console(DWORD what) {
  const bool closes = what != CTRL_C_EVENT && what != CTRL_BREAK_EVENT;
  const int n = what != CTRL_C_EVENT && signal_use(SIGBREAK) ? SIGBREAK : SIGINT;
  if (signal_use(n) == 1) return TRUE;
  const u32 bit = 1u << n, old = signals_over ? bit : __atomic_fetch_or(&cy_signals, bit, __ATOMIC_ACQ_REL);
  if (old & bit) signal_end();
  SetEvent(signal_event);
  if (closes) {
    if (signal_watch(bit)) Sleep(INFINITE); /* the main thread ends the program; Windows does after some seconds */
    signal_end();
  }
  HANDLE t = CreateThread(NULL, 1 << 16, signal_watcher, (void*)(uintptr_t)bit, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
  if (t) CloseHandle(t);
  else if (!signal_watch(bit)) signal_end();
  return TRUE;
}
static void signals_rest(void) { ResetEvent(signal_event); }
void cy_signals_init(void) {
  main_thread = &cy_th;
  signal_event = CreateEventW(NULL, TRUE, FALSE, NULL);
  DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &main_handle, 0, FALSE, DUPLICATE_SAME_ACCESS);
  SetConsoleCtrlHandler(on_console, TRUE);
}
void cy_signals_block(void) { }
static void signal_set(int n, int use) { (void)n; (void)use; }
void cy_die_interrupted(void) { ExitProcess(INTERRUPTED); }
/* Waits for h like WaitForSingleObject(). -1: a signal came */
static int wait_object(HANDLE h, DWORD ms) {
  HANDLE both[2] = { h, signal_event };
  const DWORD r = WaitForMultipleObjects(cy_on_main() && !signals_over ? 2 : 1, both, FALSE, ms);
  return r == WAIT_OBJECT_0 ? 1 : r == WAIT_OBJECT_0 + 1 ? -1 : 0;
}
#else
static pthread_t main_id;
static i64 ticks_begin, ticks_ran;
static i64 clock_ms(clockid_t c) { struct timespec t; clock_gettime(c, &t); return (i64)t.tv_sec * 1000 + t.tv_nsec / 1000000; }
static void signal_end(int n) { /* ends the program as if it knew nothing of signals */
  cy_out_rescue();
  signal(n, SIG_DFL);
  sigset_t one;
  sigemptyset(&one);
  sigaddset(&one, n);
  raise(n);
  pthread_sigmask(SIG_UNBLOCK, &one, NULL);
}
/* Comes every 50 ms as long as a signal waits, and ends the system call that the main thread is in, also when it has just entered it. */
static void on_tick(int n) {
  const int e = errno;
  const u32 left = __atomic_load_n(&cy_signals, __ATOMIC_ACQUIRE);
  if (left && !pthread_equal(pthread_self(), main_id)) pthread_kill(main_id, n);
  else if (left && patience_over(clock_ms(CLOCK_MONOTONIC) - ticks_begin, clock_ms(CLOCK_THREAD_CPUTIME_ID) - ticks_ran)) signal_end(__builtin_ctz(left));
  errno = e;
}
static void signals_timer(bool on) {
  const struct timeval t = { 0, on ? TICK_MS * 1000 : 0 };
  setitimer(ITIMER_REAL, &(struct itimerval){ t, t }, NULL);
}
static void on_signal(int n) {
  const int e = errno;
  if (!pthread_equal(pthread_self(), main_id)) { pthread_kill(main_id, n); return; } /* a thread of a foreign library got it */
  const u32 old = signals_over ? 1u << n : __atomic_fetch_or(&cy_signals, 1u << n, __ATOMIC_ACQ_REL);
  if (old >> n & 1) signal_end(n);
  else if (!old) {
    ticks_begin = clock_ms(CLOCK_MONOTONIC);
    ticks_ran = clock_ms(CLOCK_THREAD_CPUTIME_ID);
    sigaction(SIGALRM, &(struct sigaction){ .sa_handler = on_tick }, NULL);
    signals_timer(true);
  }
  errno = e;
}
static void signals_rest(void) { signals_timer(false); }
static void signal_set(int n, int use) {
  struct sigaction a = { .sa_handler = use == 2 || (n == SIGINT && !use) ? on_signal : use ? SIG_IGN : SIG_DFL }; /* no SA_RESTART: system calls shall end */
  sigaction(n, &a, NULL);
}
void cy_signals_init(void) {
  main_thread = &cy_th;
  main_id = pthread_self();
  struct sigaction old;
  if (!sigaction(SIGINT, NULL, &old) && old.sa_handler == SIG_DFL) signal_set(SIGINT, 0); /* it stays ignored in a program that a shell has started with & */
}
void cy_signals_block(void) {
  sigset_t all;
  sigemptyset(&all);
  sigaddset(&all, SIGINT);
  sigaddset(&all, SIGTERM);
  sigaddset(&all, SIGALRM);
  pthread_sigmask(SIG_BLOCK, &all, NULL);
}
void cy_die_interrupted(void) {
  signal(SIGINT, SIG_DFL);
  raise(SIGINT);
  _exit(130);
}
#endif
void cy_signals_end(bool over) { __atomic_store_n(&signals_over, over, __ATOMIC_RELAXED); }
void cy_signal_answer(void) {
  for (u32 s; (s = __atomic_load_n(&cy_signals, __ATOMIC_ACQUIRE)); ) {
    const int n = __builtin_ctz(s);
    if (!(__atomic_and_fetch(&cy_signals, ~(1u << n), __ATOMIC_ACQ_REL))) signals_rest();
    if (signal_use(n) == 2 && signal_call) {
      cy_regions_close(); /* what the function makes may stay longer than what is around this place */
      cy_th.others++;
      ((void (*)(void*, i64))signal_call->code)(signal_call->env, n);
    }
    else if (signal_use(n) != 1) cy_raise(CY_E_INTERRUPT, NULL, "%s", "");
  }
}
bool cy_signal_throws(void) {
  const u32 s = __atomic_load_n(&cy_signals, __ATOMIC_ACQUIRE);
  return s && !signal_use(__builtin_ctz(s));
}
/* For the module signal. use: 0 the usual, 1 ignore, 2 call the function */
void cys_signal_function(void* call) { signal_call = call; }
void cys_signal_use(i64 n, i64 use) {
  if (n <= 0 || n >= SIGNALS) cy_raise(CY_E_VALUE, NULL, "signal number out of range");
#ifndef _WIN32
  if (n == SIGKILL || n == SIGSTOP) cy_raise(CY_E_OS, NULL, "[Errno 22] Invalid argument");
#endif
  if (!cy_on_main()) cy_raise(CY_E_VALUE, NULL, "signal only works in main thread of the main interpreter");
  __atomic_store_n(&signal_uses[n], (u8)use, __ATOMIC_RELAXED);
  signal_set((int)n, (int)use);
}
/* For the scheduler of fibers, which waits for all of them: has the main thread to answer something? */
bool cys_signal_waits(void) { return signals_wait(); }
/* Ctrl+C, when it would raise KeyboardInterrupt: the caller does something else instead */
bool cys_signal_take(void) {
  if (!signals_wait() || signal_use(SIGINT) || !(__atomic_load_n(&cy_signals, __ATOMIC_ACQUIRE) >> SIGINT & 1)) return false;
  if (!__atomic_and_fetch(&cy_signals, ~(1u << SIGINT), __ATOMIC_ACQ_REL)) signals_rest();
  return true;
}
/* Are there functions for signals? Then a program in which everybody waits is no deadlock. */
bool cys_signal_functions(void) {
  for (int i = 0; i < SIGNALS; i++) if (signal_use(i) == 2) return true;
  return false;
}
void cys_signal_answer(void) { if (signals_wait()) cy_signal_answer(); }
/* The program sends itself a signal, as signal.raise_signal() does. The main thread answers it, whichever thread has sent it. */
void cys_signal_raise(i64 n) {
#ifdef _WIN32
  const int use = n > 0 && n < SIGNALS ? signal_use((int)n) : 0;
  if (use == 1) return;
  if (n != SIGINT && use != 2) { cy_out_flush(); TerminateProcess(GetCurrentProcess(), 3); }
  const u32 bit = 1u << n, old = __atomic_fetch_or(&cy_signals, bit, __ATOMIC_ACQ_REL);
  if (!cy_on_main() && !(old & bit)) {
    SetEvent(signal_event);
    HANDLE t = CreateThread(NULL, 1 << 16, signal_watcher, (void*)(uintptr_t)bit, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (t) CloseHandle(t);
  }
#else
  /* (the other threads have blocked it: there it would wait for ever) */
  const int e = cy_on_main() ? (raise((int)n) ? os_error() : 0) : pthread_kill(main_id, (int)n);
  if (e) fail_os((u32)e, NULL);
#endif
  if (SIGNALLED()) cy_signal_answer();
}

/* ------------------------------------------------------------------ raw handles */

/* Writes everything; returns 0 or an error code. */
static u32 write_fd(Fd fd, const char* p, i64 n, bool tty) {
  while (n > 0) {
#ifdef _WIN32
    DWORD step = (DWORD)MIN(n, tty ? 16384 : 1 << 30), done = 0;
    if (tty && step < n) while (step > 16380 && ((u8)p[step] & 0xC0) == 0x80) step--; /* keep characters whole */
    if (!WriteFile(fd, p, step, &done, NULL)) return os_error();
    if (!done) return ERROR_DISK_FULL;
#else
    (void)tty;
    ssize_t done = write(fd, p, (size_t)MIN(n, 1 << 30));
    if (done < 0) { if (errno == EINTR) continue; return os_error(); }
#endif
    p += done; n -= (i64)done;
  }
  return 0;
}

typedef struct Reader { Fd fd; char* buf; i64 pos, lim, cap; u32 err; bool tty, is_stdin; } Reader;

#ifdef _WIN32
static i64 read_console(Reader* r, char* dst, i64 n) {
  wchar_t w[4098];
  DWORD got = 0, more = 0;
  for (;;) {
    SetLastError(0);
    if (!ReadConsoleW(r->fd, w, (DWORD)MIN(n / 3, 4096), &got, NULL)) { r->err = os_error(); return -1; }
    if (got || os_error() != ERROR_OPERATION_ABORTED || !cy_on_main()) break;
    /* Ctrl+C has ended it; the handler runs on another thread and may come a moment later */
    if (WaitForSingleObject(signal_event, 1000) != WAIT_OBJECT_0) return 0;
    if (SIGNALLED()) cy_signal_answer();
  }
  if (!got || w[0] == 26) return 0; /* Ctrl+Z */
  if ((w[got - 1] & 0xFC00) == 0xD800 && ReadConsoleW(r->fd, w + got, 1, &more, NULL)) got += more;
  return WideCharToMultiByte(CP_UTF8, 0, w, (int)got, dst, (int)MIN(n, 1 << 30), NULL, NULL);
}
#endif
/* Bytes read, 0 at the end, -1 on error (r->err is set). */
static i64 read_fd(Reader* r, char* dst, i64 n) {
#ifdef _WIN32
  if (r->tty) return read_console(r, dst, n);
  const bool waits = cy_on_main() && GetFileType(r->fd) == FILE_TYPE_PIPE;
  DWORD got;
  u32 e;
  for (;;) {
    if (waits) __atomic_store_n(&main_reads, 1, __ATOMIC_SEQ_CST); /* on_console() ends the call */
    const bool ok = !(waits && SIGNALLED()) && ReadFile(r->fd, dst, (DWORD)MIN(n, 1 << 30), &got, NULL);
    e = os_error();
    if (waits) __atomic_store_n(&main_reads, 0, __ATOMIC_SEQ_CST);
    if (ok && (got || !PeekNamedPipe(r->fd, NULL, 0, NULL, NULL, NULL))) return got; /* nothing read is the end, unless it was written into a pipe */
    if (waits && SIGNALLED()) cy_signal_answer();
    else if (!ok) break;
  }
  if (e == ERROR_BROKEN_PIPE || e == ERROR_HANDLE_EOF) return 0;
#else
  ssize_t got;
  while ((got = read(r->fd, dst, (size_t)MIN(n, 1 << 30))) < 0 && errno == EINTR) if (SIGNALLED()) cy_signal_answer();
  if (got >= 0) return got;
  u32 e = os_error();
#endif
  r->err = e;
  return -1;
}
/* Reads more bytes behind the unread ones, enlarging the buffer when more than half of it is in use. False at the end
   of the input or on error. The end is not sticky: a file may grow, a terminal may go on. */
static bool fill(Reader* r) {
  if (r->is_stdin) cy_out_flush(); /* only when the program is about to wait, not for every line in the buffer */
  i64 have = r->lim - r->pos;
  if (r->pos) {
    memmove(r->buf, r->buf + r->pos, (size_t)have);
    r->pos = 0; r->lim = have;
  }
  if (have * 2 >= r->cap) {
    i64 cap = r->cap ? r->cap * 2 : IO_CAP;
    char* buf = realloc(r->buf, (size_t)cap);
    if (!buf) { r->err = E_NOMEM; return false; }
    r->buf = buf; r->cap = cap;
  }
  i64 got = read_fd(r, r->buf + have, r->cap - have);
  if (got <= 0) return false;
  r->lim += got;
  return true;
}
#ifdef _WIN32
enum { WINDOWS = 1 };
#else
enum { WINDOWS = 0 };
#endif
/* What ends a line, the argument newline= of open(): ANY_END (None) and KEPT_END ("") take "\n", "\r" and "\r\n", and ANY_END makes "\n" of them. */
enum { ANY_END, KEPT_END, LF_END, CR_END, CRLF_END };
/* Length of the next line including its end, 0 at the end of the input. The line is contiguous at buf + pos. */
static i64 next_line(Reader* r, int ends) {
  i64 scanned = 0;
  for (;;) {
    i64 have = r->lim - r->pos;
    char* p = r->buf + r->pos;
    while (have > scanned) {
      char* nl = ends == CR_END ? NULL : memchr(p + scanned, '\n', (size_t)(have - scanned));
      i64 end = nl ? nl - p + 1 : have;
      if (ends == CRLF_END && nl && (nl == p || nl[-1] != '\r')) { scanned = end; continue; }
      char* cr = ends == LF_END || ends == CRLF_END ? NULL : memchr(p + scanned, '\r', (size_t)(end - scanned));
      if (!cr) { if (nl) return end; break; }
      if (ends == CR_END || cr - p + 1 < have) return cr - p + (ends != CR_END && cr[1] == '\n' ? 2 : 1);
      scanned = cr - p; /* the last byte so far: is there a "\n" behind it? */
      if (!fill(r)) return have;
      have = r->lim - r->pos;
      p = r->buf + r->pos;
    }
    scanned = have;
    if (!fill(r)) return have;
  }
}
/* Copies up to n bytes out; fewer only at the end of the input. */
static i64 slurp(Reader* r, char* dst, i64 n) {
  i64 got = 0;
  while (got < n) {
    i64 have = MIN(r->lim - r->pos, n - got);
    if (have) {
      memcpy(dst + got, r->buf + r->pos, (size_t)have);
      r->pos += have; got += have;
    } else if (n - got >= IO_CAP) {
      i64 k = read_fd(r, dst + got, n - got);
      if (k <= 0) break;
      got += k;
    } else if (!fill(r)) break;
  }
  return got;
}
static bool is_disk_file(Fd fd) {
#ifdef _WIN32
  return GetFileType(fd) == FILE_TYPE_DISK;
#else
  struct stat st;
  return fstat(fd, &st) == 0 && S_ISREG(st.st_mode);
#endif
}
/* Bytes between the file position and the end; -1 when that is unknown (pipes, devices). */
static i64 bytes_left(Fd fd) {
  if (!is_disk_file(fd)) return -1;
#ifdef _WIN32
  LARGE_INTEGER size, pos, zero = { .QuadPart = 0 };
  if (!GetFileSizeEx(fd, &size) || !SetFilePointerEx(fd, zero, &pos, FILE_CURRENT)) return -1;
  i64 left = size.QuadPart - pos.QuadPart;
#else
  struct stat st;
  off_t pos = lseek(fd, 0, SEEK_CUR);
  if (pos < 0 || fstat(fd, &st) != 0) return -1;
  i64 left = (i64)st.st_size - (i64)pos;
#endif
  return left > 0 ? left : 0;
}
static void close_fd(Fd fd) {
#ifdef _WIN32
  CloseHandle(fd);
#else
  close(fd);
#endif
}

/* ------------------------------------------------------------------ standard output */

/* Where print() writes to while a contextlib.redirect_stdout() is open */
typedef struct Capture { struct Capture* below; i64 len, cap; char* p; } Capture;
static struct { char buf[IO_CAP]; i64 len; Fd fd; bool tty, off; Lock lock; Capture* to; } out = { .off = true, .lock = LOCK_INIT };
static bool files_flush(void);

static CY_COLD void out_failed(u32 e) {
  out.off = true;
#ifdef _WIN32
  bool pipe_closed = e == ERROR_BROKEN_PIPE || e == ERROR_NO_DATA || e == ERROR_PIPE_NOT_CONNECTED;
#else
  bool pipe_closed = e == EPIPE;
#endif
  /* Nobody can see the output any more (`prog | head`): stop, as SIGPIPE does for a C program. */
  if (!pipe_closed) warn("to standard output", e);
  files_flush();
#ifdef _WIN32
  ExitProcess(1);
#else
  _exit(1);
#endif
}
static void out_write(const char* p, i64 n) {
  u32 e = write_fd(out.fd, p, n, out.tty);
  if (CY_UNLIKELY(e)) out_failed(e);
}
/* The buffer only ever holds the data of complete cy_out calls, so characters are never split between writes. */
static void out_drain(void) {
  i64 n = out.len;
  out.len = 0;
  if (n) out_write(out.buf, n);
}
static CY_COLD void capture_put(Capture* c, const char* data, i64 len) {
  if (len > c->cap - c->len) {
    i64 cap = c->cap * 2 + len;
    char* p = realloc(c->p, (size_t)cap);
    if (!p) { unlock(&out.lock); cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
    c->p = p; c->cap = cap;
  }
  memcpy(c->p + c->len, data, (size_t)len);
  c->len += len;
}
void cys_capture_begin(void) {
  Capture* c = calloc(1, sizeof(Capture));
  if (!c) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  lock(&out.lock);
  c->below = out.to;
  out.to = c;
  unlock(&out.lock);
}
CYS_TEXT_FN(cys_capture_end, (void), ()) {
  lock(&out.lock);
  Capture* c = out.to;
  if (c) out.to = c->below;
  unlock(&out.lock);
  if (!c) return CY_S_EMPTY;
  const CyS s = cy_str_new_lossy(c->p ? c->p : "", c->len);
  free(c->p);
  free(c);
  return s;
}
void cy_out(const char* data, i64 len) {
  if (len <= 0) return;
  lock(&out.lock);
  if (CY_UNLIKELY(out.to != NULL)) {
    capture_put(out.to, data, len);
    unlock(&out.lock);
    return;
  }
  if (CY_UNLIKELY(len > IO_CAP - out.len)) {
    if (!out.off) out_drain();
    out.len = 0;
  }
  if (CY_LIKELY(len <= IO_CAP)) {
    memcpy(out.buf + out.len, data, (size_t)len);
    out.len += len;
    if (out.tty && memchr(data, '\n', (size_t)len)) out_drain();
  } else if (!out.off) out_write(data, len);
  unlock(&out.lock);
}
void cy_out_rescue(void) {
#ifndef CY_MT
  if (!out.off) out_drain();
#elif defined(_WIN32)
  if (!out.off && TryAcquireSRWLockExclusive(&out.lock)) out_drain();
#else
  if (!out.off && !pthread_mutex_trylock(&out.lock)) { out_drain(); pthread_mutex_unlock(&out.lock); }
#endif
}
void cy_out_flush(void) {
  lock(&out.lock);
  if (!out.off) out_drain();
  unlock(&out.lock);
}

/* ------------------------------------------------------------------ standard input */

static struct { Reader r; Lock lock; } in = { .r = { .fd = NO_FD, .is_stdin = true }, .lock = LOCK_INIT };

/* No text at the end and after an error */
static CyS input_line(Reader* r) {
  const int ends = WINDOWS ? ANY_END : LF_END; /* as sys.stdin has it in Python */
  i64 n = r->fd == NO_FD ? 0 : next_line(r, ends), len = n;
  if (!n || r->err) return CY_S_NONE;
  const char* p = r->buf + r->pos;
  cy_th.line_ended = p[len - 1] == '\n' || (ends == ANY_END && p[len - 1] == '\r');
  if (p[len - 1] == '\n') len--;
  if (ends == ANY_END && len && p[len - 1] == '\r') len--;
  CyS s = text_new(p, len, 0);
  r->pos += n;
  return s;
}
CY_TEXT_FN(cy_input, CY_S(prompt), CY_V(const CyLoc*, loc)) {
  cy_out(CY_S_DATA(prompt), cy_s_size(prompt));
  lock(&in.lock);
  CyS s;
  GUARDED(&in.lock, s = input_line(&in.r));
  u32 e = in.r.err;
  in.r.err = 0;
  unlock(&in.lock);
  if (CY_UNLIKELY(!cy_s_has(s))) {
    if (e) fail_os(e, loc);
    cy_raise(CY_E_EOF, loc, "EOF when reading a line");
  }
  return s;
}

/* Had the last line that this thread got from input() an end? Only the last line of all may have none. */
bool cys_input_ended(void) { return cy_th.line_ended; }
/* json: has this program made a document out of a dict whose keys are no texts? (What another thread has made comes through a channel or a lock, which is order enough.) */
static int number_keys;
void cys_json_keyed(void) { __atomic_store_n(&number_keys, 1, __ATOMIC_RELAXED); }
bool cys_json_has_keyed(void) { return __atomic_load_n(&number_keys, __ATOMIC_RELAXED); }

/* A line that is typed without being shown, for getpass. Without a terminal it is an ordinary line. */
static void show_prompt(const char* p, i64 n) {
#ifdef _WIN32
  write_fd(GetStdHandle(STD_ERROR_HANDLE), p, n, in.r.tty);
#else
  write_fd(2, p, n, in.r.tty);
#endif
}
CYS_TEXT_FN(cys_read_hidden, (CyS prompt), (prompt)) {
  static Lock one = LOCK_INIT; /* there is one terminal: a second caller would take the silent one for the usual state */
  cy_out_flush();
  lock(&one);
  bool shown = true;
#ifdef _WIN32
  HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
  DWORD mode;
  if (in.r.tty && GetConsoleMode(h, &mode)) shown = !SetConsoleMode(h, (mode | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT) & ~(DWORD)ENABLE_ECHO_INPUT);
#else
  struct termios old, quiet;
  if (in.r.tty && tcgetattr(0, &old) == 0) {
    quiet = old;
    quiet.c_lflag &= ~(tcflag_t)ECHO;
    shown = tcsetattr(0, TCSAFLUSH, &quiet) != 0;
  }
#endif
  show_prompt(CY_S_DATA(prompt), cy_s_size(prompt));
  CyS s = CY_S_NONE;
  CyHandler e;
  if (CY_TRY(e)) { s = cy_input(CY_S_NONE, NULL); CY_POP(e); }
  if (!shown) {
#ifdef _WIN32
    SetConsoleMode(h, mode);
#else
    tcsetattr(0, TCSAFLUSH, &old);
#endif
    show_prompt("\n", 1);
  }
  unlock(&one);
  if (!cy_s_has(s)) cy_throw(e.exc, NULL);
  return s;
}

/* ------------------------------------------------------------------ files */

/* Lives until the File object is finalized, so that a use after close (even from another thread) is only an error. */
typedef struct FileImpl {
  Reader r;
  char* wbuf; i64 wlen;
  bool open, readable, writable;
  int ends;                     /* ANY_END ... CRLF_END */
  int how;                      /* REFUSE, LEAVE_OUT or 0 */
  char mode[8];
  Lock lock;
  struct FileImpl *prev, *next; /* list of open files */
  char path[];
} FileImpl;
static struct { FileImpl* first; Lock lock; } files = { NULL, LOCK_INIT };

static u32 file_drain(FileImpl* f) {
  i64 n = f->wlen;
  f->wlen = 0; /* dropped even on failure: retrying at close would only repeat the error */
  return n ? write_fd(f->r.fd, f->wbuf, n, false) : 0;
}
static u32 file_put(FileImpl* f, const char* p, i64 n) {
  if (n > IO_CAP - f->wlen) {
    u32 e = file_drain(f);
    if (e) return e;
    if (n >= IO_CAP) return write_fd(f->r.fd, p, n, false);
  }
  if (n <= 0) return 0;
  if (!f->wbuf && !(f->wbuf = malloc(IO_CAP))) return E_NOMEM;
  memcpy(f->wbuf + f->wlen, p, (size_t)n);
  f->wlen += n;
  return 0;
}
/* Writes a text: every "\n" becomes what the file has as the end of a line. */
static u32 file_put_text(FileImpl* f, const char* p, i64 n) {
  const char* end = f->ends == CR_END ? "\r" : f->ends == CRLF_END || (WINDOWS && f->ends == ANY_END) ? "\r\n" : NULL;
  for (const char* nl; end && (nl = memchr(p, '\n', (size_t)n)); n -= nl + 1 - p, p = nl + 1) {
    u32 e = file_put(f, p, nl - p);
    if (e || (e = file_put(f, end, (i64)strlen(end)))) return e;
  }
  return file_put(f, p, n);
}
/* Before writing to a file that was read ahead: move the position back to where the program is. */
static void drop_readahead(FileImpl* f) {
  i64 ahead = f->r.lim - f->r.pos;
  f->r.pos = f->r.lim = 0;
#ifdef _WIN32
  LARGE_INTEGER d = { .QuadPart = -ahead };
  if (ahead) SetFilePointerEx(f->r.fd, d, NULL, FILE_CURRENT);
#else
  if (ahead && lseek(f->r.fd, (off_t)-ahead, SEEK_CUR) < 0) return;
#endif
}
static CY_COLD CY_NORET void file_failed(FileImpl* f, u32 e, const CyLoc* loc) {
  char buf[256];
  if (e == E_NOMEM) fail_memory();
  Failure x = failure(e, buf);
  cy_raise(x.kind, loc, "[Errno %d] %s: %s", x.number, x.text, quoted(cy_str_z(f->path)));
}
static FileImpl* file_begin(CyFile* file, bool write, const CyLoc* loc) {
  FileImpl* f = file->impl;
  if (f) lock(&f->lock);
  if (CY_UNLIKELY(!f || !f->open)) {
    if (f) unlock(&f->lock);
    cy_raise(CY_E_VALUE, loc, "I/O operation on closed file.");
  }
  if (CY_UNLIKELY(!(write ? f->writable : f->readable))) {
    unlock(&f->lock);
    cy_raise(CY_E_OS, loc, "file is not open for %s: '%s'", write ? "writing" : "reading", f->path);
  }
  if (write) { if (f->r.lim) drop_readahead(f); }
  else if (f->wlen) f->r.err = file_drain(f);
  return f;
}
static void file_end(CyFile* file, FileImpl* f, u32 e, const CyLoc* loc) {
  if (CY_UNLIKELY(f->r.err)) { e = f->r.err; f->r.err = 0; }
  unlock(&f->lock);
  if (CY_UNLIKELY(e)) file_failed(f, e, loc);
  KEEP(file);
}
/* Reads up to limit bytes (all when negative) into a new object of type tid, behind `head` bytes. */
static char* read_object(Reader* r, i64 limit, i64 head, u32 tid, i64* len, i64* room) {
  i64 left = bytes_left(r->fd), cap = left < 0 ? IO_CAP : r->lim - r->pos + left, got = 0;
  if (limit >= 0 && limit < cap) cap = limit;
  char* obj = cy_alloc((size_t)(head + cap + 1), tid);
  for (;;) {
    got += slurp(r, obj + head + got, cap - got);
    if (got < cap || got == limit || !fill(r)) break;
    cap = cap * 2 + IO_CAP; /* size unknown, or the file is growing */
    if (limit >= 0 && limit < cap) cap = limit;
    char* bigger = cy_alloc((size_t)(head + cap + 1), tid);
    memcpy(bigger + head, obj + head, (size_t)got);
    obj = bigger;
  }
  *len = got;
  *room = cap;
  return obj;
}

static Fd open_path(OsPath path, char kind, bool plus) {
#ifdef _WIN32
  DWORD access = kind == 'r' ? GENERIC_READ : kind == 'a' ? FILE_APPEND_DATA | SYNCHRONIZE : GENERIC_WRITE;
  if (plus) access |= kind == 'a' ? GENERIC_READ : GENERIC_READ | GENERIC_WRITE;
  DWORD how = kind == 'r' ? OPEN_EXISTING : kind == 'w' ? CREATE_ALWAYS : kind == 'x' ? CREATE_NEW : OPEN_ALWAYS;
  Fd fd = CreateFileW(path, access, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, how,
                      FILE_ATTRIBUTE_NORMAL, NULL);
  LARGE_INTEGER zero = { .QuadPart = 0 };
  if (fd != NO_FD && kind == 'a') SetFilePointerEx(fd, zero, NULL, FILE_END); /* where a+ starts to read */
  if (fd == NO_FD && os_error() == ERROR_ACCESS_DENIED) {
    DWORD a = GetFileAttributesW(path);
    SetLastError(a != INVALID_FILE_ATTRIBUTES && a & FILE_ATTRIBUTE_DIRECTORY ? E_ISDIR : ERROR_ACCESS_DENIED);
  }
  return fd;
#else
  int flags = (plus ? O_RDWR : kind == 'r' ? O_RDONLY : O_WRONLY) | O_CLOEXEC;
  flags |= kind == 'w' ? O_CREAT | O_TRUNC : kind == 'x' ? O_CREAT | O_EXCL : kind == 'a' ? O_CREAT | O_APPEND : 0;
  Fd fd = open(path, flags, 0666);
  struct stat st;
  if (fd != NO_FD && fstat(fd, &st) == 0 && S_ISDIR(st.st_mode)) { close(fd); errno = EISDIR; return NO_FD; }
  if (fd != NO_FD && kind == 'a') lseek(fd, 0, SEEK_END); /* where a+ starts to read */
  return fd;
#endif
}
static bool out_of_handles(u32 e) {
#ifdef _WIN32
  return e == ERROR_TOO_MANY_OPEN_FILES;
#else
  return e == EMFILE || e == ENFILE;
#endif
}
/* how: REFUSE, LEAVE_OUT or 0 for broken UTF-8, and 8 * ANY_END ... CRLF_END */
CY_FUNC_FN(CyFile*, cy_open, CY_S(path), CY_S(mode), CY_V(i64, how), CY_V(const CyLoc*, loc)) {
  char kind = 0;
  bool plus = false, binary = false, bad = false, text = false;
  for (i64 i = 0; i < cy_s_size(mode); i++) {
    char c = CY_S_DATA(mode)[i];
    if (c == 'r' || c == 'w' || c == 'a' || c == 'x') { bad |= kind != 0; kind = c; }
    else if (c == '+') { bad |= plus; plus = true; }
    else if (c == 'b') { bad |= binary; binary = true; }
    else if (c == 't') { bad |= text; text = true; }
    else bad = true;
  }
  if (bad || !kind || (text && binary)) cy_raise(CY_E_VALUE, loc, "invalid mode: '%.*s'", (int)MIN(cy_s_size(mode), 40), CY_S_DATA(mode));

  OsPath p = os_path(path);
  CyFile* file = cy_alloc_final(sizeof(CyFile), CY_T_FILE);
  FileImpl* f = calloc(1, sizeof(FileImpl) + (size_t)cy_s_size(path) + 1);
  if (!f) fail_memory();
#ifdef CY_MT
  f->lock = (Lock)LOCK_INIT;
#endif
  file->impl = f;
  memcpy(f->path, CY_S_DATA(path), (size_t)cy_s_size(path));
  Fd fd = open_path(p, kind, plus);
  if (fd == NO_FD && out_of_handles(os_error())) { /* forgotten files may be waiting for the collector */
    cy_gc_collect();
    fd = open_path(p, kind, plus);
  }
  if (fd == NO_FD) fail_path(os_error(), path, loc);
  KEEP(p);
  f->r.fd = fd;
  f->open = true;
  f->ends = binary ? LF_END : (int)(how >> 3);
  f->how = (int)how & (REFUSE | LEAVE_OUT);
  snprintf(f->mode, sizeof f->mode, "%.*s", (int)MIN(cy_s_size(mode), 7), CY_S_DATA(mode));
  f->readable = kind == 'r' || plus;
  f->writable = kind != 'r' || plus;
  lock(&files.lock);
  f->next = files.first;
  if (f->next) f->next->prev = f;
  files.first = f;
  unlock(&files.lock);
  return file;
}
/* The reading functions: how many characters or bytes (n < 0: all) and what they return. */
static CyS read_text(FileImpl* f, i64 n) {
  Reader* r = &f->r;
  if (n < 0) {
    i64 len, room;
    char* p = read_object(r, -1, sizeof(CyObj), CY_T_BYTES, &len, &room) + sizeof(CyObj);
    return text_finish(p, len, f->how | (f->ends == ANY_END ? NEWLINES : 0));
  }
  bool any = false;
  i64 len = 0;
  while (n > 0) {
    const u8* p = (const u8*)r->buf + r->pos;
    i64 have = r->lim - r->pos;
    while (n > 0 && len < have && p[len] < 0x80 && p[len] != '\r') { len++; n--; }
    if (!n) break;
    u8 c = len < have ? p[len] : 0;
    bool cr = c == '\r' && f->ends == ANY_END;
    i64 want = cr ? 2 : c < 0xC2 || c > 0xF4 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
    if (len + want > have) { /* what is needed to tell its length may lie beyond the buffer */
      if (fill(r)) continue;
      p = (const u8*)r->buf + r->pos; /* it may have moved all the same */
    }
    if (len == have) break;
    if (cr) {
      any = true;
      len += 1 + (len + 1 < have && p[len + 1] == '\n');
    } else {
      int k = seq_len(p + len, have - len);
      len += k < 0 ? -k : k;
    }
    n--;
  }
  const char* p = r->buf + r->pos;
  CyS s = text_new(p, len, f->how | (any ? NEWLINES : 0));
  r->pos += len;
  return s;
}
static CyS read_line(FileImpl* f, i64 unused) {
  (void)unused;
  i64 n = next_line(&f->r, f->ends), len = n;
  if (!n) return CY_S_EMPTY;
  char* p = f->r.buf + f->r.pos;
  if (f->ends == ANY_END && n >= 2 && p[n - 1] == '\n' && p[n - 2] == '\r') len--;
  if (f->ends == ANY_END && p[len - 1] == '\r') p[len - 1] = '\n';
  CyS s = text_new(p, len, f->how);
  f->r.pos += n;
  return s;
}
static CyListStr* read_lines(FileImpl* f, i64 unused) {
  CyListStr* l = list_str_new();
  for (CyS s; cy_s_truth(s = read_line(f, unused));) list_str_push(l, s);
  return l;
}
static CyListU8* read_bytes(FileImpl* f, i64 n) {
  i64 len, room;
  char* buf = read_object(&f->r, n, 8, CY_T_BUF_U8, &len, &room);
  return list_u8_wrap(buf, len, room);
}
#define FILE_GET(T, file, get, n, loc) ({ \
    FileImpl* f_ = file_begin(file, false, loc); \
    T result_; \
    GUARDED(&f_->lock, result_ = get(f_, n)); \
    file_end(file, f_, 0, loc); \
    result_; })
CY_TEXT_FN(cy_file_read, CY_V(CyFile*, f), CY_V(i64, n), CY_V(const CyLoc*, loc)) { return FILE_GET(CyS, f, read_text, n, loc); }
CY_TEXT_FN(cy_file_readline, CY_V(CyFile*, f), CY_V(const CyLoc*, loc)) { return FILE_GET(CyS, f, read_line, 0, loc); }
CyListStr* cy_file_readlines(CyFile* f, const CyLoc* loc) { return FILE_GET(CyListStr*, f, read_lines, 0, loc); }
CyListU8* cy_file_read_bytes(CyFile* f, i64 n, const CyLoc* loc) { return FILE_GET(CyListU8*, f, read_bytes, n, loc); }
CY_FUNC_FN(i64, cy_file_write, CY_V(CyFile*, file), CY_S(s), CY_V(const CyLoc*, loc)) {
  FileImpl* f = file_begin(file, true, loc);
  file_end(file, f, file_put_text(f, CY_S_DATA(s), cy_s_size(s)), loc);
  KEEP(s.a);
  return cy_str_len(s);
}
void cy_file_write_bytes(CyFile* file, CyListU8* b, const CyLoc* loc) {
  FileImpl* f = file_begin(file, true, loc);
  file_end(file, f, file_put(f, (const char*)b->data, CY_LEN(b)), loc);
}
void cy_file_flush(CyFile* file, const CyLoc* loc) {
  FileImpl* f = file->impl;
  if (f && f->open && !f->writable) return;
  f = file_begin(file, true, loc);
  file_end(file, f, file_drain(f), loc);
}
static u32 file_shut(FileImpl* f) {
  lock(&f->lock);
  u32 e = 0;
  if (f->open) {
    e = file_drain(f);
    f->open = false;
    close_fd(f->r.fd);
    free(f->r.buf);
    free(f->wbuf);
    f->r = (Reader){ .fd = NO_FD };
    f->wbuf = NULL;
    lock(&files.lock);
    if (f->prev) f->prev->next = f->next; else files.first = f->next;
    if (f->next) f->next->prev = f->prev;
    unlock(&files.lock);
  }
  unlock(&f->lock);
  return e;
}
/* Position of the program in the file: that of the system without what was read ahead or not written yet */
static i64 file_at(FileImpl* f, const CyLoc* loc) {
#ifdef _WIN32
  LARGE_INTEGER pos, zero = { .QuadPart = 0 };
  i64 at = SetFilePointerEx(f->r.fd, zero, &pos, FILE_CURRENT) ? pos.QuadPart : -1;
#else
  i64 at = (i64)lseek(f->r.fd, 0, SEEK_CUR);
#endif
  if (at < 0) { u32 e = os_error(); unlock(&f->lock); file_failed(f, e, loc); }
  return at + f->wlen - (f->r.lim - f->r.pos);
}
static FileImpl* file_any(CyFile* file) {
  FileImpl* f = file->impl;
  if (f) lock(&f->lock);
  if (CY_UNLIKELY(!f || !f->open)) {
    if (f) unlock(&f->lock);
    cy_raise(CY_E_VALUE, NULL, "I/O operation on closed file.");
  }
  return f;
}
i64 cys_file_tell(CyFile* file) {
  FileImpl* f = file_any(file);
  i64 at = file_at(f, NULL);
  unlock(&f->lock);
  KEEP(file);
  return at;
}
i64 cys_file_seek(CyFile* file, i64 offset, i64 whence) {
  FileImpl* f = file_any(file);
  if (whence < 0 || whence > 2 || (whence == 0 && offset < 0)) {
    unlock(&f->lock);
    if (whence) cy_raise(CY_E_VALUE, NULL, "invalid whence (%lld, should be 0, 1 or 2)", (long long)whence);
    cy_raise(CY_E_VALUE, NULL, "negative seek value %lld", (long long)offset);
  }
  i64 to = whence == 1 ? file_at(f, NULL) + offset : offset;
  u32 e = file_drain(f);
  f->r.pos = f->r.lim = 0;
#ifdef _WIN32
  LARGE_INTEGER d = { .QuadPart = to }, at = { .QuadPart = 0 };
  if (!e && !SetFilePointerEx(f->r.fd, d, &at, whence == 2 ? FILE_END : FILE_BEGIN)) e = os_error();
  to = at.QuadPart;
#else
  if (!e && (to = (i64)lseek(f->r.fd, (off_t)to, whence == 2 ? SEEK_END : SEEK_SET)) < 0) e = os_error();
#endif
  file_end(file, f, e, NULL);
  return to;
}
/* Cuts the file after `size` bytes (or fills it with zeros up to there); size < 0: where the program is. The position stays. */
i64 cys_file_truncate(CyFile* file, i64 size) {
  FileImpl* f = file_begin(file, true, NULL);
  u32 e = file_drain(f);
  i64 at = file_at(f, NULL);
  if (size < 0) size = at;
#ifdef _WIN32
  LARGE_INTEGER d = { .QuadPart = size }, back = { .QuadPart = at };
  if (!e && (!SetFilePointerEx(f->r.fd, d, NULL, FILE_BEGIN) || !SetEndOfFile(f->r.fd))) e = os_error();
  SetFilePointerEx(f->r.fd, back, NULL, FILE_BEGIN);
#else
  if (!e && ftruncate(f->r.fd, (off_t)size) != 0) e = os_error();
#endif
  file_end(file, f, e, NULL);
  return size;
}
static void* read_line_bytes(FileImpl* f, i64 unused) {
  (void)unused;
  i64 n = next_line(&f->r, LF_END);
  CyListU8* l = list_u8_new(f->r.buf + f->r.pos, n);
  f->r.pos += n;
  return l;
}
CyListU8* cys_file_line(CyFile* f) { return FILE_GET(CyListU8*, f, read_line_bytes, 0, NULL); }
CYS_TEXT_FN(cys_file_name, (CyFile* file), (file)) { FileImpl* f = file->impl; const CyS s = cy_str_z(f ? f->path : ""); KEEP(file); return s; } /* the finalizer frees f */
CYS_TEXT_FN(cys_file_mode, (CyFile* file), (file)) { FileImpl* f = file->impl; const CyS s = cy_str_z(f ? f->mode : ""); KEEP(file); return s; }
bool cys_file_can(CyFile* file, bool write) { FileImpl* f = file->impl; return f && (write ? f->writable : f->readable); }
bool cys_file_closed(CyFile* file) { FileImpl* f = file->impl; return !f || !f->open; }
bool cys_file_isatty(CyFile* file) { FileImpl* f = file->impl; return f && f->open && !is_disk_file(f->r.fd); }

void cy_file_close(CyFile* file) {
  FileImpl* f = file->impl;
  if (!f) return;
  u32 e = file_shut(f);
  if (e) file_failed(f, e, NULL);
  KEEP(file);
}
void cy_file_finalize(void* obj) {
  FileImpl* f = ((CyFile*)obj)->impl;
  if (!f) return;
  ((CyFile*)obj)->impl = NULL;
  u32 e = file_shut(f);
  if (e) warn(f->path, e);
  free(f);
}
/* Only tries the locks: their owner may be waiting for the list lock, or for a slow device. False when a file was busy. */
static bool files_flush(void) {
  bool all = true;
  lock(&files.lock);
  for (FileImpl* f = files.first; f; f = f->next) {
    if (!f->writable) continue;
    if (!try_lock(&f->lock)) { all = false; continue; }
    u32 e = file_drain(f);
    unlock(&f->lock);
    if (e) warn(f->path, e);
  }
  unlock(&files.lock);
  return all;
}

/* ------------------------------------------------------------------ start and end of the program */

#ifdef _WIN32
static Fd std_handle(DWORD which, bool* tty) {
  HANDLE h = GetStdHandle(which);
  DWORD mode;
  *tty = h && h != NO_FD && GetConsoleMode(h, &mode);
  return h ? h : NO_FD;
}
void cy_io_init(void) { /* gc.c has set the console to UTF-8 */
  out.fd = std_handle(STD_OUTPUT_HANDLE, &out.tty);
  in.r.fd = std_handle(STD_INPUT_HANDLE, &in.r.tty);
  out.off = out.fd == NO_FD;
}
#else
void cy_io_init(void) {
  /* A standard stream that was closed by the parent must not become the number of the first file that is opened. */
  while (fcntl(0, F_GETFD) < 0 || fcntl(1, F_GETFD) < 0 || fcntl(2, F_GETFD) < 0) if (open("/dev/null", O_RDWR) < 0) break;
  signal(SIGPIPE, SIG_IGN); /* reported as an error instead; child processes get the default back */
  out.fd = 1; out.tty = isatty(1); out.off = false;
  in.r.fd = 0; in.r.tty = isatty(0);
}
#endif
void cys_sleep(f64 seconds);
/* Other threads may still be at work. After this nobody writes to the standard output any more: the end of the program would cut a line in two. */
void cy_io_shutdown(void) {
  cy_out_flush();
  for (int i = 0; i < 100 && !files_flush(); i++) cys_sleep(0.001);
  lock(&out.lock);
  if (!out.off) out_drain();
}

/* ------------------------------------------------------------------ time */

f64 cys_time_now(void) {
#ifdef _WIN32
  FILETIME ft;
  GetSystemTimePreciseAsFileTime(&ft);
  i64 t = (i64)((u64)ft.dwHighDateTime << 32 | ft.dwLowDateTime) - 116444736000000000;
  return (f64)t / 1e7;
#else
  struct timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  return (f64)ts.tv_sec + (f64)ts.tv_nsec / 1e9;
#endif
}
i64 cys_time_ns(void) {
#ifdef _WIN32
  static i64 freq;
  LARGE_INTEGER t, f;
  i64 hz = __atomic_load_n(&freq, __ATOMIC_RELAXED);
  if (!hz) {
    QueryPerformanceFrequency(&f);
    hz = f.QuadPart;
    __atomic_store_n(&freq, hz, __ATOMIC_RELAXED);
  }
  QueryPerformanceCounter(&t);
  return t.QuadPart / hz * 1000000000 + t.QuadPart % hz * 1000000000 / hz;
#else
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (i64)ts.tv_sec * 1000000000 + ts.tv_nsec;
#endif
}
f64 cys_time_mono(void) { return (f64)cys_time_ns() / 1e9; }

bool (*cy_sleep_hook)(f64 seconds); /* this and cy_socket_hook are set once, maybe while other threads run */
static void sleep_here(f64 seconds);
void cys_sleep(f64 seconds) {
  if (!(seconds >= 0)) cy_raise(CY_E_VALUE, NULL, "sleep length must be non-negative");
  bool (*hook)(f64) = __atomic_load_n(&cy_sleep_hook, __ATOMIC_ACQUIRE);
  if (CY_UNLIKELY(hook != NULL) && hook(seconds)) return;
  sleep_here(seconds);
}
/* False when it ends early because the main thread has a signal to answer */
static bool nap(f64 seconds) {
  const f64 end = cys_time_mono() + seconds;
  while (seconds > 0) {
    if (signals_wait()) return false;
    const f64 step = MIN(seconds, 1e6);
#ifdef _WIN32
    /* Sleep() is only as fine as the 15.6 ms system tick */
    HANDLE t = CreateWaitableTimerExW(NULL, NULL, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
    LARGE_INTEGER due = { .QuadPart = -(i64)(step * 1e7) };
    if (t && SetWaitableTimer(t, &due, 0, NULL, NULL, FALSE)) wait_object(t, INFINITE);
    else Sleep((DWORD)(step * 1e3));
    if (t) CloseHandle(t);
    seconds = step < 1e6 && !signals_wait() ? 0 : end - cys_time_mono();
#else
    struct timespec ts = { (time_t)step, (long)((step - floor(step)) * 1e9) };
    const bool ended = nanosleep(&ts, NULL) != 0;
    seconds = step < 1e6 && !ended ? 0 : end - cys_time_mono();
#endif
  }
  return true;
}
static void sleep_here(f64 seconds) {
  const f64 end = cys_time_mono() + seconds;
  while (!nap(seconds)) {
    cy_signal_answer();
    seconds = end - cys_time_mono();
  }
}
#ifndef _WIN32
/* setenv() of the C library moves the table of the variables and frees the old one, while another thread may be reading it: in getenv(), or inside of getaddrinfo(), localtime_r() or a
   driver, where no lock of ours helps. So changes are made here, one at a time, and a table that was in use is never freed: each new one is twice as large. The texts stay, too, as they do
   with setenv(). Readers of ours take the lock, so they see every variable while another one is removed. */
static Lock env_lock = LOCK_INIT;
static char** env_find(const char* name, size_t n) { /* with the lock */
  for (char** e = environ; e && *e; e++) if (!strncmp(*e, name, n) && (*e)[n] == '=') return e;
  return NULL;
}
static char** env_copy(size_t room) { /* with the lock: with this many free places, and the end */
  size_t n = 0;
  while (environ && environ[n]) n++;
  char** t = calloc(n + room + 1, sizeof *t);
  if (t && n) memcpy(t, environ, n * sizeof *t);
  return t;
}
const char* cy_getenv(const char* name) { /* NULL when it is not set; the text stays */
  const size_t n = strlen(name);
  lock(&env_lock);
  char** e = env_find(name, n);
  const char* v = e ? *e + n + 1 : NULL;
  unlock(&env_lock);
  return v;
}
bool cy_setenv(const char* name, const char* value) { /* NULL removes it. False: no memory */
  static char** ours;
  static size_t places; /* of `ours`, without that of the end */
  const size_t n = strlen(name), size = value ? strlen(value) + 1 : 0;
  char* text = value ? malloc(n + 1 + size) : NULL;
  if (value && !text) return false;
  if (value) { memcpy(text, name, n); text[n] = '='; memcpy(text + n + 1, value, size); }
  bool ok = true;
  lock(&env_lock);
  char** e = env_find(name, n);
  if (value && e) __atomic_store_n(e, text, __ATOMIC_RELEASE);
  else if (value) {
    size_t used = 0;
    while (environ && environ[used]) used++;
    if (environ != ours || used == places) {
      char** t = env_copy(used + 16);
      if ((ok = t != NULL)) { t[used] = text; ours = t; places = used + used + 16; __atomic_store_n(&environ, t, __ATOMIC_RELEASE); }
    } else { ours[used + 1] = NULL; __atomic_store_n(&ours[used], text, __ATOMIC_RELEASE); }
  }
  for (; !value && e; e = env_find(name, n)) /* it may be there more than once */
    for (char** x = e; *x; x++) __atomic_store_n(x, x[1], __ATOMIC_RELEASE);
  unlock(&env_lock);
  if (!ok) free(text);
  return ok;
}
static char** env_now(void) { /* for free(); the texts in it stay as they are */
  lock(&env_lock);
  char** t = env_copy(0);
  unlock(&env_lock);
  if (!t) fail_memory();
  return t;
}
#endif
i64 cys_utc_offset(i64 when) {
#ifdef _WIN32
  if (when < -11644473600 || when > 910692730085) return 0;
  ULARGE_INTEGER t = { .QuadPart = (u64)(when + 11644473600) * 10000000 }, l;
  FILETIME ft = { t.LowPart, t.HighPart }, lf;
  SYSTEMTIME utc, local;
  if (!FileTimeToSystemTime(&ft, &utc) || !SystemTimeToTzSpecificLocalTimeEx(NULL, &utc, &local) ||
      !SystemTimeToFileTime(&local, &lf)) return 0;
  l.LowPart = lf.dwLowDateTime; l.HighPart = lf.dwHighDateTime;
  return ((i64)l.QuadPart - (i64)t.QuadPart) / 10000000;
#else
  time_t t = (time_t)when;
  struct tm tm;
  lock(&env_lock); /* it reads TZ */
  const i64 away = localtime_r(&t, &tm) ? (i64)tm.tm_gmtoff : 0;
  unlock(&env_lock);
  return away;
#endif
}

/* The name of the time zone, as the system has it: at this moment (UTC), or on Windows, where it has two of them, that of the summer or of the rest of the year */
CYS_TEXT_FN(cys_zone_name, (i64 when, bool summer), (when, summer)) {
#ifdef _WIN32
  (void)when;
  TIME_ZONE_INFORMATION z;
  if (GetTimeZoneInformation(&z) == TIME_ZONE_ID_INVALID) return CY_S_EMPTY;
  const wchar_t* w = summer ? z.DaylightName : z.StandardName;
  return narrow(w, (i64)wcslen(w));
#else
  (void)summer;
  time_t t = (time_t)when;
  struct tm tm;
  char name[64] = "";
  lock(&env_lock); /* the C library reads TZ, and may change the text of the name when another thread has changed that */
  if (localtime_r(&t, &tm) && tm.tm_zone) snprintf(name, sizeof name, "%s", tm.tm_zone);
  unlock(&env_lock);
  return cy_str_z(name);
#endif
}

/* ------------------------------------------------------------------ process environment */

i64 cys_random_u64(void) {
  u64 v = 0;
  bool ok = false;
#ifdef _WIN32
  typedef BOOL(WINAPI * Fill)(void*, SIZE_T);
  typedef LONG(WINAPI * Gen)(void*, void*, ULONG, ULONG);
  static Fill cached;
  Fill fn = __atomic_load_n(&cached, __ATOMIC_ACQUIRE);
  if (!fn) {
    HMODULE m = LoadLibraryExW(L"bcryptprimitives.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    fn = m ? (Fill)(void*)GetProcAddress(m, "ProcessPrng") : NULL;
    __atomic_store_n(&cached, fn, __ATOMIC_RELEASE);
  }
  if (fn) ok = fn(&v, sizeof v);
  else {
    HMODULE m = LoadLibraryExW(L"bcrypt.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    Gen gen = m ? (Gen)(void*)GetProcAddress(m, "BCryptGenRandom") : NULL;
    ok = gen && gen(NULL, &v, sizeof v, 2 /* BCRYPT_USE_SYSTEM_PREFERRED_RNG */) == 0;
  }
#elif defined(__linux__)
  ssize_t n;
  do n = getrandom(&v, sizeof v, 0); while (n < 0 && errno == EINTR);
  ok = n == (ssize_t)sizeof v;
#else
  ok = getentropy(&v, sizeof v) == 0;
#endif
  if (!ok) cy_raise(CY_E_OS, NULL, "no system random number generator");
  i64 r;
  memcpy(&r, &v, sizeof r);
  return r;
}
#ifdef _WIN32
/* Calls a Win32 function of the form "fill buffer, return length or the size needed" until the result fits. */
#define GROWING(w, n, CALL) \
  DWORD n = 0; wchar_t* w = NULL; \
  for (DWORD cap_ = 300;; cap_ = n + 1) { \
    w = widen_n(NULL, 0, cap_); \
    SetLastError(0); \
    n = CALL; \
    if (n < cap_) break; \
  }
#endif
CYS_TEXT_FN(cys_getenv, (CyS name), (name)) { /* None when it is not set */
#ifdef _WIN32
  wchar_t* key = widen(name);
  GROWING(w, n, GetEnvironmentVariableW(key, w, cap_));
  if (!n && os_error() == ERROR_ENVVAR_NOT_FOUND) return CY_S_NONE;
  return narrow(w, n);
#else
  const char* v = cy_getenv(os_path(name));
  return v ? cy_str_z(v) : CY_S_NONE;
#endif
}
void cys_setenv(CyS name, CyS value) {
  if (!cy_s_size(name) || memchr(CY_S_DATA(name), '=', (size_t)cy_s_size(name))) cy_raise(CY_E_VALUE, NULL, "illegal environment variable name");
#ifdef _WIN32
  wchar_t *k = widen(name), *v = cy_s_has(value) ? widen(value) : NULL;
  if (!SetEnvironmentVariableW(k, v) && !(!v && os_error() == ERROR_ENVVAR_NOT_FOUND)) fail_os(os_error(), NULL);
#else
  const char *k = os_path(name), *v = cy_s_has(value) ? os_path(value) : NULL;
  if (!cy_setenv(k, v)) fail_memory();
#endif
}
CyListStr* cys_environ(void) {
  CyListStr* l = list_str_new();
#ifdef _WIN32
  wchar_t* block = GetEnvironmentStringsW();
  for (wchar_t* e = block; e && *e; e += wcslen(e) + 1) {
    wchar_t* eq = wcschr(e + 1, '='); /* skips the hidden "=C:=..." entries */
    if (*e != '=' && eq) list_str_push(l, narrow(e, eq - e));
  }
  if (block) FreeEnvironmentStringsW(block);
#else
  char** t = env_now();
  for (char** e = t; *e; e++) {
    char* eq = strchr(*e, '=');
    if (eq) list_str_push(l, cy_str_new_lossy(*e, eq - *e));
  }
  free(t);
#endif
  return l;
}
CyListStr* cys_args(void) {
  CyListStr* l = list_str_new();
  for (int i = 0; i < cy_argc; i++) list_str_push(l, cy_str_z(cy_argv[i]));
  return l;
}
CYS_TEXT_FN(cys_cwd, (void), ()) {
#ifdef _WIN32
  GROWING(w, n, GetCurrentDirectoryW(cap_, w));
  return narrow(w, n);
#else
  char* p = getcwd(NULL, 0);
  if (!p) fail_os(os_error(), NULL);
  CyS s = cy_str_z(p);
  free(p);
  return s;
#endif
}
CYS_TEXT_FN(cys_exe_path, (void), ()) { /* the running program; "" when the system does not tell */
#ifdef _WIN32
  wchar_t w[32768];
  DWORD n = GetModuleFileNameW(NULL, w, 32768);
  return n && n < 32768 ? narrow(w, n) : CY_S_EMPTY;
#elif defined(__linux__)
  char p[4096];
  ssize_t n = readlink("/proc/self/exe", p, sizeof p);
  return n > 0 && n < (ssize_t)sizeof p ? cy_str_new_lossy(p, n) : CY_S_EMPTY;
#else
  return CY_S_EMPTY;
#endif
}
/* Logical processors: those that this process may use, or all of them. 0 when the system does not tell */
i64 cys_cpu_count(bool all) {
#ifdef _WIN32
  DWORD_PTR mine, every;
  if (!all && GetActiveProcessorGroupCount() == 1 && GetProcessAffinityMask(GetCurrentProcess(), &mine, &every)) return __builtin_popcountll(mine);
  return GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
#else
#ifdef __linux__
  cpu_set_t set;
  if (!all && sched_getaffinity(0, sizeof set, &set) == 0) return CPU_COUNT(&set);
#endif
  const long n = sysconf(_SC_NPROCESSORS_ONLN);
  return n > 0 ? n : 0;
#endif
}
/* See ahead.h. Two threads may look at the same time and find the same. */
i64 cy_cache_bytes;
i64 cy_find_cache(void) {
  i64 best = 8 << 20;
#if defined(__x86_64__) || defined(__i386__)
  u32 a, b, c, d;
  __cpuid(0, a, b, c, d);
  const u32 leaf = b == 0x68747541 ? 0x8000001D : 4; /* "Auth"enticAMD has a table of its own */
  if (leaf == 4 ? a >= 4 : __get_cpuid_max(0x80000000, NULL) >= leaf) {
    for (u32 i = 0; i < 8; i++) {
      __cpuid_count(leaf, i, a, b, c, d);
      if (!(a & 31)) break;
      if ((a >> 5 & 7) < 3) continue;
      const i64 size = (i64)((b >> 22) + 1) * ((b >> 12 & 0x3FF) + 1) * ((b & 0xFFF) + 1) * ((i64)c + 1);
      best = size < 4 << 20 ? 4 << 20 : size > 32 << 20 ? 32 << 20 : size; /* others use it, too */
    }
  }
#endif
  __atomic_store_n(&cy_cache_bytes, best, __ATOMIC_RELAXED);
  return best;
}
void cys_chdir(CyS path) {
#ifdef _WIN32
  if (!SetCurrentDirectoryW(os_path(path))) fail_path(os_error(), path, NULL);
#else
  if (chdir(os_path(path)) != 0) fail_path(os_error(), path, NULL);
#endif
}
/* For the modules os, platform, socket and sys */
bool cys_isatty(i64 fd) {
#ifdef _WIN32
  HANDLE h = GetStdHandle(fd == 0 ? STD_INPUT_HANDLE : fd == 1 ? STD_OUTPUT_HANDLE : STD_ERROR_HANDLE);
  DWORD mode;
  return h && h != INVALID_HANDLE_VALUE && GetConsoleMode(h, &mode);
#else
  return isatty((int)fd) != 0;
#endif
}
void cys_exit_now(i64 code) { _exit((int)code); } /* without flushing anything */
i64 cys_ppid(void) {
#ifdef _WIN32
  /* the parent is in the public part of what NtQueryInformationProcess tells */
  typedef struct { void* r1; void* peb; void* r2[2]; ULONG_PTR pid, parent; } Info;
  typedef LONG (WINAPI *Query)(HANDLE, int, void*, ULONG, ULONG*);
  Info info = { 0 };
  Query q = (Query)(void*)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationProcess");
  return q && q(GetCurrentProcess(), 0, &info, sizeof info, NULL) == 0 ? (i64)info.parent : 0;
#else
  return getppid();
#endif
}
CYS_TEXT_FN(cys_hostname, (void), ()) {
#ifdef _WIN32
  wchar_t w[256];
  DWORD n = 256;
  return GetComputerNameExW(ComputerNameDnsHostname, w, &n) ? narrow(w, n) : CY_S_EMPTY;
#else
  char p[256];
  if (gethostname(p, sizeof p) != 0) return CY_S_EMPTY;
  p[sizeof p - 1] = 0;
  return cy_str_z(p);
#endif
}
/* "10.0.26200" on Windows, "6.8.0-45-generic" on Linux */
CYS_TEXT_FN(cys_os_version, (void), ()) {
#ifdef _WIN32
  typedef LONG (WINAPI *Version)(OSVERSIONINFOW*);
  OSVERSIONINFOW v = { .dwOSVersionInfoSize = sizeof v };
  Version f = (Version)(void*)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion");
  char t[64];
  if (!f || f(&v)) return CY_S_EMPTY;
  snprintf(t, sizeof t, "%lu.%lu.%lu", v.dwMajorVersion, v.dwMinorVersion, v.dwBuildNumber);
  return cy_str_z(t);
#else
  struct utsname u;
  return uname(&u) == 0 ? cy_str_z(u.release) : CY_S_EMPTY;
#endif
}
CYS_TEXT_FN(cys_machine, (void), ()) {
#if defined(__x86_64__) && defined(_WIN32)
  return cy_str_z("AMD64");
#elif defined(__x86_64__)
  return cy_str_z("x86_64");
#elif defined(_WIN32) || defined(__APPLE__)
  return cy_str_z("arm64");
#else
  return cy_str_z("aarch64");
#endif
}
/* Permissions as os.chmod() takes them. Windows knows only "read-only". */
void cys_chmod(CyS path, i64 mode) {
#ifdef _WIN32
  OsPath p = os_path(path);
  DWORD a = GetFileAttributesW(p);
  if (a == INVALID_FILE_ATTRIBUTES || !SetFileAttributesW(p, mode & 0200 ? a & ~(DWORD)FILE_ATTRIBUTE_READONLY : a | FILE_ATTRIBUTE_READONLY)) fail_path(os_error(), path, NULL);
#else
  if (chmod(os_path(path), (mode_t)mode) != 0) fail_path(os_error(), path, NULL);
#endif
}
bool cys_writable(CyS path) {
#ifdef _WIN32
  DWORD a = GetFileAttributesW(os_path(path));
  return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY || !(a & FILE_ATTRIBUTE_READONLY));
#else
  return access(os_path(path), W_OK) == 0;
#endif
}
/* Bytes of the disk that holds the path: all of them, or those that this user may still write */
i64 cys_disk(CyS path, bool free) {
#ifdef _WIN32
  ULARGE_INTEGER mine, all;
  if (!GetDiskFreeSpaceExW(os_path(path), &mine, &all, NULL)) fail_path(os_error(), path, NULL);
  return (i64)(free ? mine : all).QuadPart;
#else
  struct statvfs v;
  if (statvfs(os_path(path), &v) != 0) fail_path(os_error(), path, NULL);
  return (i64)v.f_frsize * (i64)(free ? v.f_bavail : v.f_blocks);
#endif
}
/* Processor time of this process in nanoseconds */
i64 cys_cpu_time(void) {
#ifdef _WIN32
  FILETIME a, b, k, u;
  if (!GetProcessTimes(GetCurrentProcess(), &a, &b, &k, &u)) return 0;
  return (i64)((((u64)k.dwHighDateTime << 32) | k.dwLowDateTime) + (((u64)u.dwHighDateTime << 32) | u.dwLowDateTime)) * 100;
#else
  struct timespec t;
  return clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t) == 0 ? (i64)t.tv_sec * 1000000000 + t.tv_nsec : 0;
#endif
}
i64 cys_pid(void) {
#ifdef _WIN32
  return GetCurrentProcessId();
#else
  return getpid();
#endif
}
CYS_TEXT_FN(cys_platform, (void), ()) {
#ifdef _WIN32
  return CY_S_LIT("windows");
#elif defined(__APPLE__)
  return CY_S_LIT("macos");
#else
  return CY_S_LIT("linux");
#endif
}

/* ------------------------------------------------------------------ file system */

static bool is_sep(char c) {
#ifdef _WIN32
  if (c == '\\') return true;
#endif
  return c == '/';
}
typedef struct Stat { bool dir, regular; i64 size; f64 mtime; } Stat;

static u32 stat_path(CyS path, Stat* st) {
  *st = (Stat){ 0 };
#ifdef _WIN32
  WIN32_FILE_ATTRIBUTE_DATA a;
  wchar_t* w = os_path(path);
  if (!GetFileAttributesExW(w, GetFileExInfoStandard, &a)) return os_error();
  if (a.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) { /* follow links */
    BY_HANDLE_FILE_INFORMATION b;
    HANDLE h = CreateFileW(w, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == NO_FD) return os_error();
    bool ok = GetFileInformationByHandle(h, &b);
    u32 e = os_error();
    CloseHandle(h);
    if (!ok) return e;
    a.dwFileAttributes = b.dwFileAttributes;
    a.ftLastWriteTime = b.ftLastWriteTime;
    a.nFileSizeHigh = b.nFileSizeHigh; a.nFileSizeLow = b.nFileSizeLow;
  }
  st->dir = a.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY;
  st->regular = !st->dir;
  st->size = (i64)((u64)a.nFileSizeHigh << 32 | a.nFileSizeLow);
  i64 t = (i64)((u64)a.ftLastWriteTime.dwHighDateTime << 32 | a.ftLastWriteTime.dwLowDateTime);
  st->mtime = (f64)(t - 116444736000000000) / 1e7;
#else
  struct stat s;
  if (stat(os_path(path), &s) != 0) return os_error();
  st->dir = S_ISDIR(s.st_mode);
  st->regular = S_ISREG(s.st_mode);
  st->size = (i64)s.st_size;
#ifdef __APPLE__
  st->mtime = (f64)s.st_mtimespec.tv_sec + (f64)s.st_mtimespec.tv_nsec / 1e9;
#else
  st->mtime = (f64)s.st_mtim.tv_sec + (f64)s.st_mtim.tv_nsec / 1e9;
#endif
#endif
  return 0;
}
/* No file has a null character in its name: a question is answered with no, everything else raises ValueError, as in Python */
static bool has_nul(CyS path) { return memchr(CY_S_DATA(path), 0, (size_t)cy_s_size(path)) != NULL; }
bool cys_exists(CyS path) { Stat st; return !has_nul(path) && !stat_path(path, &st); }
bool cys_isfile(CyS path) { Stat st; return !has_nul(path) && !stat_path(path, &st) && st.regular; }
bool cys_isdir(CyS path) { Stat st; return !has_nul(path) && !stat_path(path, &st) && st.dir; }
i64 cys_filesize(CyS path) {
  Stat st;
  u32 e = stat_path(path, &st);
  if (e) fail_path(e, path, NULL);
  return st.size;
}
f64 cys_mtime(CyS path) {
  Stat st;
  u32 e = stat_path(path, &st);
  if (e) fail_path(e, path, NULL);
  return st.mtime;
}
/* What the system knows about a path, for the module os, 14 numbers: st_mode, inode, device, number of names, user, group, size; the seconds of the times of access, change and
   creation (elsewhere than on Windows: of the inode); on Windows the tag of a link; the nanoseconds of the three times. (Nanoseconds since 1970 in one number end in the year 2262.)
   `follow`: of what a link leads to. Gives the number of the error, or 0; with `must` an error is raised. */
typedef struct ListI64 { CY_LIST_FIELDS(i64) } ListI64;
#ifdef _WIN32
static HANDLE open_link(CyS path, DWORD access, bool follow) {
  return CreateFileW(os_path(path), access, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
                     FILE_FLAG_BACKUP_SEMANTICS | (follow ? 0 : FILE_FLAG_OPEN_REPARSE_POINT), NULL);
}
/* What the directory says about one of its entries; false when it says nothing. This works for files that may not be opened, and does not follow links. */
static bool entry_of(CyS path, WIN32_FIND_DATAW* d) {
  const char* p = CY_S_DATA(path);
  i64 n = cy_s_size(path);
  while (n > 0 && is_sep(p[n - 1])) n--;
  if (!n || (n == 2 && p[1] == ':')) return false;
  HANDLE h = FindFirstFileW(os_path(n < cy_s_size(path) ? cy_str_new(p, n) : path), d);
  if (h == NO_FD) return false;
  FindClose(h);
  return true;
}
static void put_time(i64* v, int i, FILETIME f) {
  const i64 t = (i64)((u64)f.dwHighDateTime << 32 | f.dwLowDateTime), s = t / 10000000;
  v[7 + i] = s - 11644473600;
  v[11 + i] = (t - s * 10000000) * 100;
}
static u32 stat_into(CyS path, bool follow, i64* v) {
  BY_HANDLE_FILE_INFORMATION b = { 0 };
  FILE_ATTRIBUTE_TAG_INFO tag = { 0, 0 };
  bool strange = false; /* what a tag stands for cannot be opened: the entry itself has to do */
  HANDLE h = open_link(path, FILE_READ_ATTRIBUTES, follow);
  if (h == NO_FD) {
    const u32 e = os_error();
    WIN32_FIND_DATAW d;
    if (e == ERROR_ACCESS_DENIED || e == ERROR_SHARING_VIOLATION) {
      if (!entry_of(path, &d)) return e;
      if (d.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
        if (follow || !IsReparseTagNameSurrogate(d.dwReserved0)) return e;
        tag.ReparseTag = d.dwReserved0;
      }
      b.dwFileAttributes = d.dwFileAttributes;
      b.ftLastAccessTime = d.ftLastAccessTime; b.ftLastWriteTime = d.ftLastWriteTime; b.ftCreationTime = d.ftCreationTime;
      b.nFileSizeHigh = d.nFileSizeHigh; b.nFileSizeLow = d.nFileSizeLow;
    } else if (e == ERROR_CANT_ACCESS_FILE && follow) {
      strange = true;
      follow = false;
      h = open_link(path, FILE_READ_ATTRIBUTES, false);
      if (h == NO_FD) return os_error();
    } else return e;
  }
  if (h != NO_FD) {
    const bool ok = GetFileInformationByHandle(h, &b);
    const u32 e = os_error();
    if (ok && !follow && b.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) GetFileInformationByHandleEx(h, FileAttributeTagInfo, &tag, sizeof tag);
    CloseHandle(h);
    if (!ok) return e;
    if (tag.ReparseTag && IsReparseTagNameSurrogate(tag.ReparseTag)) {
      if (strange) return ERROR_CANT_ACCESS_FILE; /* a link that cannot be followed */
    } else if (tag.ReparseTag && !strange) return stat_into(path, true, v); /* no link: a file in the cloud, for example */
  }
  v[0] = (b.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY ? 0040111 : 0100000) | (b.dwFileAttributes & FILE_ATTRIBUTE_READONLY ? 0444 : 0666);
  if (tag.ReparseTag == IO_REPARSE_TAG_SYMLINK) v[0] = (v[0] & 07777) | 0120000;
  v[1] = (i64)((u64)b.nFileIndexHigh << 32 | b.nFileIndexLow);
  v[2] = b.dwVolumeSerialNumber;
  v[3] = b.nNumberOfLinks;
  v[4] = v[5] = 0;
  v[6] = (i64)((u64)b.nFileSizeHigh << 32 | b.nFileSizeLow);
  put_time(v, 0, b.ftLastAccessTime); put_time(v, 1, b.ftLastWriteTime); put_time(v, 2, b.ftCreationTime);
  v[10] = tag.ReparseTag;
  return 0;
}
#else
static u32 stat_into(CyS path, bool follow, i64* v) {
  struct stat s;
  if ((follow ? stat : lstat)(os_path(path), &s) != 0) return os_error();
  v[0] = s.st_mode; v[1] = (i64)s.st_ino; v[2] = (i64)s.st_dev; v[3] = (i64)s.st_nlink; v[4] = s.st_uid; v[5] = s.st_gid; v[6] = (i64)s.st_size;
#ifdef __APPLE__
  const struct timespec t[3] = { s.st_atimespec, s.st_mtimespec, s.st_ctimespec };
#else
  const struct timespec t[3] = { s.st_atim, s.st_mtim, s.st_ctim };
#endif
  for (int i = 0; i < 3; i++) { v[7 + i] = (i64)t[i].tv_sec; v[11 + i] = t[i].tv_nsec; }
  v[10] = 0;
  return 0;
}
#endif
i64 cys_stat(CyS path, bool follow, bool must, void* list) {
  const u32 e = !must && has_nul(path) ? E_INVAL : stat_into(path, follow, ((ListI64*)list)->data);
  if (e && must) fail_path(e, path, NULL);
  return e;
}
#ifdef _WIN32
/* The names of the further streams of a file or directory, ":note:$DATA": NTFS has them, and only a copy by the system takes them along */
CyListStr* cys_streams(CyS path) {
  CyListStr* l = list_str_new();
  WIN32_FIND_STREAM_DATA d;
  HANDLE h = FindFirstStreamW(os_path(path), FindStreamInfoStandard, &d, 0);
  if (h == NO_FD) return l;
  do {
    if (wcscmp(d.cStreamName, L"::$DATA")) list_str_push(l, narrow(d.cStreamName, (i64)wcslen(d.cStreamName)));
  } while (FindNextStreamW(h, &d));
  FindClose(h);
  return l;
}
#else
CyListStr* cys_streams(CyS path) { (void)path; return list_str_new(); }
#endif
/* Where a link leads to, as it is written in it */
CYS_TEXT_FN(cys_readlink, (CyS path), (path)) {
#ifdef _WIN32
  struct { ULONG tag; USHORT length, reserved, at, bytes, shown_at, shown_bytes; union { struct { ULONG flags; WCHAR text[8190]; } link; WCHAR text[8192]; }; } r;
  HANDLE h = open_link(path, 0, false);
  if (h == NO_FD) fail_path(os_error(), path, NULL);
  DWORD n;
  const bool ok = DeviceIoControl(h, FSCTL_GET_REPARSE_POINT, NULL, 0, &r, sizeof r, &n, NULL);
  const u32 e = os_error();
  CloseHandle(h);
  if (!ok) fail_path(e == ERROR_NOT_A_REPARSE_POINT ? E_INVAL : e, path, NULL);
  if (r.tag != IO_REPARSE_TAG_SYMLINK && r.tag != IO_REPARSE_TAG_MOUNT_POINT) cy_raise(CY_E_VALUE, NULL, "not a symbolic link");
  WCHAR* w = (r.tag == IO_REPARSE_TAG_SYMLINK ? r.link.text : r.text) + r.at / 2;
  if (r.bytes > 8 && w[0] == '\\' && w[1] == '?' && w[2] == '?' && w[3] == '\\') w[1] = '\\'; /* \\??\\ is the name inside of the system */
  return narrow(w, r.bytes / 2);
#else
  for (size_t cap = 256;; cap *= 4) {
    char* p = text_alloc((i64)cap);
    const ssize_t n = readlink(os_path(path), p, cap);
    if (n < 0) fail_path(os_error(), path, NULL);
    if ((size_t)n < cap) return text_finish(p, n, 0);
  }
#endif
}
/* A second name for the file `target`: a link that holds the text, or another entry for the same file. `dir`: Windows has links to directories of their own. */
void cys_link(CyS target, CyS path, bool symbolic, bool dir) {
#ifdef _WIN32
  if (symbolic ? CreateSymbolicLinkW(os_path(path), widen(target), (dir ? SYMBOLIC_LINK_FLAG_DIRECTORY : 0) | 2 /* without the rights of an administrator */)
               : CreateHardLinkW(os_path(path), os_path(target), NULL)) return;
#else
  (void)dir;
  if ((symbolic ? symlink : link)(symbolic ? cy_cstr(target) : os_path(target), os_path(path)) == 0) return;
#endif
  fail_paths(os_error(), target, path);
}
/* Sets the times of access and of change: a list of the seconds and nanoseconds (0 to 999999999) of both, or an empty one: now */
void cys_utime(CyS path, void* list, bool follow) {
  const ListI64* l = list;
  const bool given = CY_LEN(l) == 4;
#ifdef _WIN32
  FILETIME t[2];
  GetSystemTimeAsFileTime(&t[0]);
  t[1] = t[0];
  for (int i = 0; given && i < 2; i++) {
    const i64 s = l->data[2 * i];
    if (s < -11644473600 || s > 910692730085) fail_path(E_INVAL, path, NULL); /* FILETIME begins in 1601 */
    const u64 k = (u64)(s + 11644473600) * 10000000 + (u64)l->data[2 * i + 1] / 100;
    t[i] = (FILETIME){ (DWORD)k, (DWORD)(k >> 32) };
  }
  HANDLE h = open_link(path, FILE_WRITE_ATTRIBUTES, follow);
  const bool ok = h != NO_FD && SetFileTime(h, NULL, &t[0], &t[1]);
  const u32 e = os_error();
  if (h != NO_FD) CloseHandle(h);
  if (!ok) fail_path(e, path, NULL);
#else
  struct timespec t[2];
  for (int i = 0; i < 2; i++) t[i] = given ? (struct timespec){ (time_t)l->data[2 * i], (long)l->data[2 * i + 1] } : (struct timespec){ 0, UTIME_NOW };
  if (utimensat(AT_FDCWD, os_path(path), t, follow ? 0 : AT_SYMLINK_NOFOLLOW) != 0) fail_path(os_error(), path, NULL);
#endif
}
/* Windows: the name that the system has for an existing path, without links and short names; "" when there is none */
CYS_TEXT_FN(cys_finalpath, (CyS path), (path)) {
#ifdef _WIN32
  HANDLE h = open_link(path, 0, true);
  if (h == NO_FD) return CY_S_EMPTY;
  static const DWORD most = 32768;
  wchar_t* w = malloc(most * sizeof *w);
  const DWORD n = w ? GetFinalPathNameByHandleW(h, w, most, VOLUME_NAME_DOS) : 0;
  CloseHandle(h);
  CyS s = n && n < most ? narrow(w, n) : CY_S_EMPTY;
  free(w);
  return s;
#else
  return path;
#endif
}
CyListStr* cys_listdir(CyS path) {
  CyListStr* l = list_str_new();
#ifdef _WIN32
  WIN32_FIND_DATAW d;
  Stat st;
  u32 e = stat_path(path, &st);
  if (!e && !st.dir) e = ERROR_DIRECTORY;
  if (e) fail_path(e, path, NULL);
  CyS pattern = cy_str_concat(path, CY_S_LIT("\\*"));
  HANDLE h = FindFirstFileExW(os_path(pattern), FindExInfoBasic, &d, FindExSearchNameMatch, NULL, FIND_FIRST_EX_LARGE_FETCH);
  if (h == NO_FD) {
    if (os_error() != ERROR_FILE_NOT_FOUND) fail_path(os_error(), path, NULL);
    return l; /* the empty root of a drive */
  }
  do {
    if (wcscmp(d.cFileName, L".") && wcscmp(d.cFileName, L"..")) list_str_push(l, narrow(d.cFileName, (i64)wcslen(d.cFileName)));
  } while (FindNextFileW(h, &d));
  FindClose(h);
#else
  DIR* d = opendir(os_path(path));
  if (!d) fail_path(os_error(), path, NULL);
  for (struct dirent* e; (e = readdir(d));)
    if (strcmp(e->d_name, ".") && strcmp(e->d_name, "..")) list_str_push(l, cy_str_z(e->d_name));
  closedir(d);
#endif
  return l;
}
static u32 make_dir(CyS path) {
#ifdef _WIN32
  return CreateDirectoryW(os_path(path), NULL) ? 0 : os_error();
#else
  return mkdir(os_path(path), 0777) == 0 ? 0 : os_error();
#endif
}
void cys_mkdir(CyS path, bool parents) {
  if (parents) /* errors are ignored here: when they matter, the last directory cannot be made either */
    for (i64 i = 1; i < cy_s_size(path); i++) {
      const char* p = CY_S_DATA(path);
      if (is_sep(p[i]) && !is_sep(p[i - 1]) && p[i - 1] != ':') make_dir(cy_str_new(p, i));
    }
  u32 e = make_dir(path);
  if (e && !(parents && cys_isdir(path))) fail_path(e, path, NULL);
}
void cys_remove(CyS path) {
#ifdef _WIN32
  wchar_t* w = os_path(path);
  if (DeleteFileW(w)) return;
  u32 e = os_error();
  DWORD a = GetFileAttributesW(w);
  if (e == ERROR_ACCESS_DENIED && a != INVALID_FILE_ATTRIBUTES && a & FILE_ATTRIBUTE_DIRECTORY) {
    /* A link to a directory goes, another directory does not, whatever tag it has; "link/" means the directory that the link leads to */
    WIN32_FIND_DATAW d;
    if (a & FILE_ATTRIBUTE_REPARSE_POINT && !is_sep(CY_S_DATA(path)[cy_s_size(path) - 1]) && entry_of(path, &d) &&
        (d.dwReserved0 == IO_REPARSE_TAG_SYMLINK || d.dwReserved0 == IO_REPARSE_TAG_MOUNT_POINT) && RemoveDirectoryW(os_path(path))) return;
    e = E_ISDIR;
  }
  fail_path(e, path, NULL);
#else
  if (unlink(os_path(path)) != 0) fail_path(os_error(), path, NULL);
#endif
}
void cys_rmdir(CyS path) {
#ifdef _WIN32
  if (!RemoveDirectoryW(os_path(path))) fail_path(os_error(), path, NULL);
#else
  if (rmdir(os_path(path)) != 0) fail_path(os_error(), path, NULL);
#endif
}
/* replace: an existing file `to` goes. Without it that is an error on Windows; the other systems always replace it, as in Python. */
void cys_rename(CyS from, CyS to, bool replace) {
#ifdef _WIN32
  const wchar_t *a = os_path(from), *b = os_path(to);
  bool ok = false;
  /* While somebody has one of the two files open Windows refuses, and a virus scanner opens every file that was just written for a moment. So this is not taken
     for an answer at once, but asked again for a quarter of a second. It may also be this program that has forgotten to close it: open(path).read() closes the
     file when the collector finds it. */
  for (DWORD ms = 1; !(ok = MoveFileExW(a, b, MOVEFILE_COPY_ALLOWED | (replace ? MOVEFILE_REPLACE_EXISTING : 0))) && ms < 256; ms *= 2) {
    const DWORD e = GetLastError(), what = GetFileAttributesW(a), there = GetFileAttributesW(b);
    const bool none = there == INVALID_FILE_ATTRIBUTES && GetLastError() == ERROR_FILE_NOT_FOUND; /* then a refusal is about the folder */
    if ((e != ERROR_ACCESS_DENIED && e != ERROR_SHARING_VIOLATION) || what & FILE_ATTRIBUTE_DIRECTORY || (none && e == ERROR_ACCESS_DENIED) ||
        (there != INVALID_FILE_ATTRIBUTES && there & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_READONLY))) {
      SetLastError(e);
      break;
    }
    if (ms == 4) cy_gc_collect();
    Sleep(ms);
  }
#else
  (void)replace;
  bool ok = rename(os_path(from), os_path(to)) == 0;
#endif
  if (ok) return;
  fail_paths(os_error(), from, to);
}
/* Copies a file with all that belongs to it, on Windows also its further streams and attributes. link: a link is copied as a link. false: Windows does not allow it (a hidden or
   read-only file `to`, a link without the rights for it); a copy by reading and writing may still work. */
bool cys_copyfile(CyS from, CyS to, bool link) {
#ifdef _WIN32
  if (CopyFileExW(os_path(from), os_path(to), NULL, NULL, NULL, COPY_FILE_ALLOW_DECRYPTED_DESTINATION | (link ? COPY_FILE_COPY_SYMLINK : 0))) return true;
  const u32 e = os_error();
  if (e == ERROR_ACCESS_DENIED || e == ERROR_INVALID_NAME || (link && e == ERROR_PRIVILEGE_NOT_HELD)) return false;
  fail_path(e, is_missing(e) && cys_exists(from) ? to : from, NULL);
#else
  (void)link;
  Reader r = { .fd = open_path(os_path(from), 'r', false) };
  if (r.fd == NO_FD) fail_path(os_error(), from, NULL);
  struct stat a, b;
  bool known = fstat(r.fd, &a) == 0;
  if (known && stat(os_path(to), &b) == 0 && a.st_dev == b.st_dev && a.st_ino == b.st_ino) {
    close(r.fd);
    fail_path(EINVAL, to, NULL); /* opening it for writing would erase the source */
  }
  int w = open(os_path(to), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, known ? a.st_mode & 0777 : 0666);
  u32 e = w < 0 ? os_error() : 0;
  if (e) { close(r.fd); fail_path(e, to, NULL); }
  char buf[IO_CAP];
  i64 n;
  while (!e && (n = read_fd(&r, buf, sizeof buf)) > 0) e = write_fd(w, buf, n, false);
  if (close(w) != 0 && !e) e = os_error();
  close(r.fd);
  if (r.err) fail_path(r.err, from, NULL);
  if (e) fail_path(e, to, NULL);
  return true;
#endif
}
CYS_TEXT_FN(cys_tempdir, (void), ()) {
#ifdef _WIN32
  GROWING(w, n, GetTempPathW(cap_, w));
  while (n > 3 && w[n - 1] == '\\') n--;
  return narrow(w, n);
#else
  const char* t = cy_getenv("TMPDIR");
  return cy_str_z(t && *t ? t : "/tmp");
#endif
}
CYS_TEXT_FN(cys_abspath, (CyS path), (path)) {
  if (!cy_s_size(path)) return cys_cwd_text();
#ifdef _WIN32
  i64 n;
  wchar_t* w = full_path(widen(path), &n);
  if (!w) fail_path(os_error(), path, NULL);
  while (n > 3 && w[n - 1] == '\\') n--;
  return narrow(w, n);
#else
  no_nul(path);
  CyS cwd = CY_S_DATA(path)[0] == '/' ? CY_S_EMPTY : cys_cwd_text();
  char* p = text_alloc(cy_s_size(cwd) + cy_s_size(path) + 2);
  i64 n = 0;
  for (int part = 0; part < 2; part++) {
    const char* src = part ? CY_S_DATA(path) : CY_S_DATA(cwd);
    const i64 most = cy_s_size(part ? path : cwd);
    for (i64 i = 0, j; i < most; i = j + 1) {
      for (j = i; j < most && src[j] != '/';) j++;
      i64 len = j - i;
      const char* c = src + i;
      if (!len || (len == 1 && c[0] == '.')) continue;
      if (len == 2 && c[0] == '.' && c[1] == '.') { while (n && p[--n] != '/') { } continue; }
      p[n++] = '/';
      memcpy(p + n, c, (size_t)len);
      n += len;
    }
  }
  if (!n) p[n++] = '/';
  return text_finish(p, n, 0);
#endif
}

/* ------------------------------------------------------------------ handles */

/* Child results and sockets are named by numbers: slot + 1 in the low half, the slot's generation in the high half. A stale
   or invented number is an error, never a wild access. What a handle stands for is released by its last user: another
   thread may close it at any time. */
#ifdef _WIN32
typedef SOCKET Sock;
#define NO_SOCK INVALID_SOCKET
#else
typedef int Sock;
#define NO_SOCK (-1)
#endif
typedef struct Bytes { char* p; i64 len, cap; bool failed; } Bytes;
typedef struct Run { i64 code; Bytes out, err; } Run;
typedef struct Proc Proc;
enum { FREE_SLOT, RUN_SLOT, SOCK_SLOT, PROC_SLOT };
/* state: how many calls use the handle now, SLOT_CLOSED, and above it the generation that the handle has to have. It is changed in one step, so that using a handle needs no lock.
   A place that is free counts as closed. Everything else is changed only with the lock, and run, sock and kind only while nobody can use the handle. run: a Run or a Proc */
typedef struct Slot { u64 state; u32 kind, next_free, owners; bool guest; void* run; Sock sock; i64 tls; void (*tls_drop)(i64 tls); } Slot;
#define SLOT_CLOSED ((u64)1 << 32)
#define SLOT_GEN(state) ((u32)((state) >> 33))
#define HANDLE_GEN(h) ((u32)((u64)(h) >> 32))
/* The places lie in rows of 16, 32, 64, ... that stay where they are. */
static struct { Slot* row[28]; u32 rows, free; Lock lock; } table = { { NULL }, 0, 0, LOCK_INIT };
/* The place of a handle, whoever has it now; NULL: there is none */
static Slot* slot_at(i64 h) {
  const u32 id = (u32)h;
  if (h <= 0 || !id || id > 0xFFFFFFF0u) return NULL;
  const u32 x = id + 15, r = 27 - (u32)__builtin_clz(x);
  Slot* row = __atomic_load_n(&table.row[r], __ATOMIC_ACQUIRE);
  return row ? row + (x - (16u << r)) : NULL;
}
static u64 slot_state(const Slot* s) { return __atomic_load_n(&s->state, __ATOMIC_ACQUIRE); }

static void sock_close(Sock s);
static void proc_free(Proc* p);
static void run_free(Run* run) { free(run->out.p); free(run->err.p); free(run); }
static void release(u32 kind, void* run, Sock sock) {
  if (kind == SOCK_SLOT) sock_close(sock);
  else if (kind == PROC_SLOT) proc_free(run);
  else run_free(run);
}
static i64 handle_new(u32 kind, void* run, Sock sock) {
  lock(&table.lock);
  if (!table.free) {
    const u32 r = table.rows, n = 16u << r;
    Slot* s = r < sizeof table.row / sizeof *table.row ? calloc(n, sizeof(Slot)) : NULL;
    if (!s) { unlock(&table.lock); release(kind, run, sock); fail_memory(); }
    for (u32 i = n; i > 0; i--) { s[i - 1].state = SLOT_CLOSED; s[i - 1].next_free = table.free; table.free = n - 16 + i; }
    __atomic_store_n(&table.row[r], s, __ATOMIC_RELEASE);
    table.rows++;
  }
  const u32 id = table.free;
  Slot* s = slot_at(id);
  table.free = s->next_free;
  s->kind = kind; s->owners = 0; s->guest = false; s->run = run; s->sock = sock; s->tls = 0; s->tls_drop = NULL;
  const u32 gen = SLOT_GEN(slot_state(s));
  __atomic_store_n(&s->state, (u64)gen << 33, __ATOMIC_RELEASE); /* from here on it can be used */
  const i64 h = (i64)((u64)gen << 32 | id);
  unlock(&table.lock);
  return h;
}
/* The slot of a live handle or NULL; call with the table locked. */
static Slot* slot_of(i64 h, u32 kind) {
  Slot* s = slot_at(h);
  return s && s->kind == kind && SLOT_GEN(slot_state(s)) == HANDLE_GEN(h) ? s : NULL;
}
/* With the lock, when it is closed and nobody uses it */
static void slot_free(Slot* s) {
  if (s->tls_drop) s->tls_drop(s->tls);
  release(s->kind, s->run, s->sock);
  s->kind = FREE_SLOT;
  s->next_free = table.free;
  u32 r = 0;
  while (s < table.row[r] || s >= table.row[r] + (16u << r)) r++;
  table.free = (u32)(s - table.row[r]) + (16u << r) - 15;
  __atomic_store_n(&s->state, (u64)((SLOT_GEN(slot_state(s)) + 1) & 0x7FFFFFFF) << 33 | SLOT_CLOSED, __ATOMIC_RELEASE);
}
void cy_slot_tls(i64 socket, i64 tls, void (*drop)(i64 tls)) {
  lock(&table.lock);
  Slot* s = slot_of(socket, SOCK_SLOT);
  if (s) { s->tls = tls; s->tls_drop = drop; }
  unlock(&table.lock);
}
/* A socket or a child process belongs to the objects of the library that hold its number: each has such a cell in its field `_own`, a `File` for the language. A cell that
   is sent to another thread counts once more there. When the last one is gone, in whatever thread, the handle is closed, as in Python when its last name goes. */
CyFile* cys_own(i64 h) {
  cy_count_owned();
  CyOwner* o = cy_alloc_final(sizeof(CyOwner), CY_T_OWNER);
  lock(&table.lock);
  Slot* s = slot_at(h);
  if (s && SLOT_GEN(slot_state(s)) == HANDLE_GEN(h)) { s->owners++; o->handle = h; }
  unlock(&table.lock);
  return (CyFile*)(void*)o;
}
void cy_owner_more(void* cell, const void* from) {
  const i64 h = ((const CyOwner*)from)->handle;
  (void)cell; /* its bytes are copied already */
  lock(&table.lock);
  Slot* s = slot_at(h);
  if (s && SLOT_GEN(slot_state(s)) == HANDLE_GEN(h)) s->owners++;
  unlock(&table.lock);
}
/* The system has few handles, often 1024 for a program, and garbage of another thread cannot be collected from here. So every thread sees to it that it does not hold many
   that it has forgotten: from time to time it counts its cells whose handle is still open. Closed ones cost nothing: a program that closes what it opens never collects for this. */
bool cys_is_open(i64 h) {
  const Slot* s = slot_at(h);
  return s && SLOT_GEN(slot_state(s)) == HANDLE_GEN(h);
}
static bool owner_open(const void* cell) {
  return cys_is_open(((const CyOwner*)cell)->handle);
}
u32 cys_left_open(void);
void cy_count_owned(void) {
  enum { FEW = 16 };
  if (++cy_th.owned < FEW) return;
  cy_th.owned = 0;
  if (cys_left_open() < MAX(cy_th.own_most, FEW)) return;
  cy_gc_collect();
  cy_th.own_most = 2 * cys_left_open() + FEW;
}
static void slot_close(Slot* s);
void cy_guest_gone(i64 h) { /* one owner less */
  lock(&table.lock);
  Slot* s = slot_at(h);
  /* a handle that was closed by hand has another generation now, and may belong to somebody else */
  if (s && SLOT_GEN(slot_state(s)) == HANDLE_GEN(h) && !--s->owners && !(slot_state(s) & SLOT_CLOSED)) slot_close(s);
  unlock(&table.lock);
}
void cy_owner_gone(void* cell) {
  CyOwner* o = cell;
  const i64 h = o->handle;
  o->handle = 0;
  if (h) cy_guest_gone(h);
}
/* Starts the use of a handle; false when it is not open. */
static bool slot_done(i64 h, u32 kind);
static bool slot_use(i64 h, u32 kind, Slot* copy) {
  Slot* s = slot_at(h);
  if (!s) return false;
  u64 w = slot_state(s);
  do if (SLOT_GEN(w) != HANDLE_GEN(h) || w & SLOT_CLOSED) return false;
  while (!__atomic_compare_exchange_n(&s->state, &w, w + 1, true, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE));
  if (s->kind != kind) { slot_done(h, kind); return false; }
  copy->run = s->run;
  copy->sock = s->sock;
  return true;
}
/* Ends it; true when the handle was closed meanwhile. The last one that uses a closed handle frees its place: whoever closes it does that only when nobody uses it. */
static bool slot_done(i64 h, u32 kind) {
  (void)kind;
  Slot* s = slot_at(h);
  const u64 w = __atomic_fetch_sub(&s->state, 1, __ATOMIC_ACQ_REL);
  if (!(w & SLOT_CLOSED)) return false;
  if ((u32)w == 1) {
    lock(&table.lock);
    slot_free(s);
    unlock(&table.lock);
  }
  return true;
}

/* ------------------------------------------------------------------ child processes */

static bool bytes_room(Bytes* b) {
  if (b->cap - b->len >= 4096) return true;
  i64 cap = b->cap ? b->cap * 2 : IO_CAP;
  char* p = realloc(b->p, (size_t)cap);
  if (!p) { b->failed = true; return false; }
  b->p = p; b->cap = cap;
  return true;
}

enum { STOP = -3 }; /* a wait of the main thread that ended because of a signal */
enum { INHERITED, PIPED, NOWHERE, JOINED }; /* what the child gets as stdin, stdout and stderr */
static i64 now_ms(void) { return cys_time_ns() / 1000000; }
#ifdef _WIN32
typedef struct Pump { HANDLE h, thread; Bytes* to; const char* from; i64 len; } Pump;
struct Proc {
  HANDLE process;
  Pump pump[3];
  Fd fd[3];         /* our ends of the pipes, or NO_FD */
  Bytes got[2];     /* from stdout and stderr */
  char* input;
  i64 input_len, code, id;
  bool talking, ended;
  Lock lock;        /* of `code` and `ended`, and for as long as `id` must be that of our child; never held while waiting */
  Lock pipes;       /* of all the rest: one thread at a time talks with it */
};
static void proc_drop(Proc* p) { free(p->got[0].p); free(p->got[1].p); free(p->input); free(p); }
/* Uses no GC memory of its own, so it may run on a plain thread even without CY_MT. */
static DWORD WINAPI pump(void* arg) {
  Pump* p = arg;
  DWORD n;
  if (p->from) write_fd(p->h, p->from, p->len, false); /* a child that does not read its input is not an error */
  else while (bytes_room(p->to) && ReadFile(p->h, p->to->p + p->to->len, (DWORD)MIN(p->to->cap - p->to->len, 1 << 30), &n, NULL))
    p->to->len += n; /* 0 after an empty write; at the end ReadFile fails */
  CloseHandle(p->h);
  return 0;
}
static void pump_start(Pump* p) {
  p->thread = CreateThread(NULL, 1 << 16, pump, p, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
  if (!p->thread) pump(p);
}
/* Ends it. The child has ended, but one that it has started itself may hold the other end of the pipe for a long time. */
static void pump_stop(Pump* p) {
  while (WaitForSingleObject(p->thread, 10) == WAIT_TIMEOUT) CancelSynchronousIo(p->thread);
  CloseHandle(p->thread);
}

/* Quotes for the rules of the Microsoft C runtime: backslashes count only in front of a quote. */
static wchar_t* quote_arg(wchar_t* o, const wchar_t* s, bool always) {
  if (!always && *s && !wcspbrk(s, L" \t\n\v\"")) { while (*s) *o++ = *s++; return o; }
  *o++ = '"';
  for (;; s++) {
    i64 slashes = 0;
    while (*s == '\\') { s++; slashes++; }
    if (!*s) slashes *= 2; else if (*s == '"') slashes = slashes * 2 + 1;
    while (slashes--) *o++ = '\\';
    if (!*s) break;
    *o++ = *s;
  }
  *o++ = '"';
  return o;
}
static bool is_program(const wchar_t* path) {
  DWORD a = GetFileAttributesW(path);
  return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}
/* The program is looked up in PATH only: CreateProcess would also search the current directory. ".exe" may be missing, also
   after a name with a dot such as python3.11. */
static wchar_t* find_program(CyS name) {
  wchar_t *w = widen(name), *exe = widen_n(CY_S_DATA(name), cy_s_size(name), 4);
  wcscat(exe, L".exe");
  if (wcspbrk(w, L"\\/:")) return is_program(w) ? w : is_program(exe) ? exe : NULL;
  GROWING(path, np, GetEnvironmentVariableW(L"PATH", path, cap_));
  if (!np || !*w) return NULL;
  for (int i = 0; i < 2; i++) {
    GROWING(found, n, SearchPathW(path, i ? exe : w, L".exe", cap_, found, NULL));
    if (n) return found;
  }
  return NULL;
}
static bool is_batch(const wchar_t* program) {
  size_t n = wcslen(program);
  while (n && (program[n - 1] == ' ' || program[n - 1] == '.')) n--;
  return n >= 4 && (!_wcsnicmp(program + n - 4, L".bat", 4) || !_wcsnicmp(program + n - 4, L".cmd", 4));
}
/* Only cmd.exe can run a batch file. It parses the line again with rules that quoting cannot satisfy in general, so the
   arguments must not contain anything special to it. *program becomes the program to start. */
static wchar_t* command_line(CyListStr* argv, wchar_t** program) {
  static const wchar_t shell[] = L"cmd.exe /e:ON /v:OFF /d /s /c \"";
  bool batch = is_batch(*program);
  i64 n = CY_LEN(argv), size = 40 + (i64)wcslen(*program);
  for (i64 i = 0; i < n; i++) size += cy_s_size(argv->data[i]) * 2 + 3;
  wchar_t *line = widen_n(NULL, 0, size), *o = line;
  if (batch) { wcscpy(line, shell); o += wcslen(shell); }
  for (i64 i = 0; i < n; i++) {
    wchar_t* a = batch && !i ? *program : widen(argv->data[i]);
    if (batch && wcspbrk(a, i ? L"\"%!^&|<>()\r\n" : L"\"%\r\n"))
      cy_raise(CY_E_VALUE, NULL, "unsafe character in an argument for a batch file");
    if (batch && !i) for (wchar_t* c = a; *c; c++) if (*c == '/') *c = '\\'; /* a slash would start an option */
    if (i) *o++ = ' ';
    o = quote_arg(o, a, batch && (!i || wcspbrk(a, L",;="))); /* which separate arguments there as well */
  }
  if (batch) {
    *o++ = '"';
    GROWING(system, k, GetSystemDirectoryW(system, cap_ - 8));
    *program = wcscat(system, L"\\cmd.exe");
  }
  *o = 0;
  if (o - line > 32766) cy_raise(CY_E_OS, NULL, "Argument list too long");
  return line;
}
/* The environment of a child as "NAME=value" texts, or NULL for ours */
static wchar_t* environment_block(CyListStr* env) {
  if (!env) return NULL;
  i64 n = CY_LEN(env), size = 2;
  for (i64 i = 0; i < n; i++) size += cy_s_size(env->data[i]) + 1;
  wchar_t *block = widen_n(NULL, 0, size), *o = block;
  for (i64 i = 0; i < n; i++) {
    wchar_t* w = widen(env->data[i]);
    size_t k = wcslen(w);
    memcpy(o, w, (k + 1) * sizeof *w);
    o += k + 1;
  }
  if (!n) *o++ = 0;
  *o = 0;
  return block;
}
/* One end of a pipe, or what else the child gets as stdin, stdout or stderr */
static u32 child_end(int i, int how, HANDLE child[3], HANDLE mine[3]) {
  SECURITY_ATTRIBUTES inherit = { sizeof inherit, NULL, TRUE };
  if (how == PIPED) {
    if (!(i ? CreatePipe(&mine[i], &child[i], &inherit, 0) : CreatePipe(&child[0], &mine[0], &inherit, 0))) return os_error();
    SetHandleInformation(mine[i], HANDLE_FLAG_INHERIT, 0);
    return 0;
  }
  HANDLE from = how == JOINED ? child[1] : how == INHERITED ? GetStdHandle(!i ? STD_INPUT_HANDLE : i == 1 ? STD_OUTPUT_HANDLE : STD_ERROR_HANDLE) : NULL;
  if (from && from != INVALID_HANDLE_VALUE &&
      DuplicateHandle(GetCurrentProcess(), from, GetCurrentProcess(), &child[i], 0, TRUE, DUPLICATE_SAME_ACCESS)) return 0;
  child[i] = CreateFileW(L"NUL", i ? GENERIC_WRITE : GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &inherit, OPEN_EXISTING, 0, NULL);
  if (child[i] == INVALID_HANDLE_VALUE) { child[i] = NULL; return os_error(); }
  return 0;
}
static u32 proc_start(Proc* p, CyListStr* argv, const int how[3], CyS cwd, CyListStr* env) {
  wchar_t* program = find_program(argv->data[0]);
  if (!program) return ERROR_FILE_NOT_FOUND;
  wchar_t* line = command_line(argv, &program);
  wchar_t* block = environment_block(env);
  wchar_t* folder = cy_s_truth(cwd) ? os_path(cwd) : NULL;
  HANDLE child[3] = { 0 }, mine[3] = { 0 };
  u32 e = 0;
  for (int i = 0; i < 3 && !e; i++) e = child_end(i, how[i], child, mine);

  /* Only these three handles are inherited. Otherwise a child started at the same time by another thread would keep our
     pipe open and the reads below would not end. */
  _Alignas(16) char attrs[256];
  SIZE_T size = sizeof attrs;
  STARTUPINFOEXW si = { .StartupInfo = { .cb = sizeof si, .dwFlags = STARTF_USESTDHANDLES, .hStdInput = child[0],
                                         .hStdOutput = child[1], .hStdError = child[2] } };
  PROCESS_INFORMATION pi = { 0 };
  si.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)attrs;
  if (!e && !InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &size)) e = os_error();
  if (!e) {
    DWORD flags = EXTENDED_STARTUPINFO_PRESENT | (block ? CREATE_UNICODE_ENVIRONMENT : 0);
    if (!UpdateProcThreadAttribute(si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, child, sizeof child, NULL, NULL) ||
        !CreateProcessW(program, line, NULL, NULL, TRUE, flags, block, folder, &si.StartupInfo, &pi)) e = os_error();
    DeleteProcThreadAttributeList(si.lpAttributeList);
  }
  for (int i = 0; i < 3; i++) if (child[i]) CloseHandle(child[i]);
  KEEP(block);
  KEEP(line);
  if (e) {
    for (int i = 0; i < 3; i++) if (mine[i]) CloseHandle(mine[i]);
    return e;
  }
  CloseHandle(pi.hThread);
  p->process = pi.hProcess;
  p->id = pi.dwProcessId;
  for (int i = 0; i < 3; i++) p->fd[i] = mine[i] ? mine[i] : NO_FD;
  return 0;
}
static int proc_wait(Proc* p, i64 ms) {
  const int got = ms ? wait_object(p->process, ms < 0 ? INFINITE : (DWORD)MIN(ms, 0x7FFFFFFF)) : WaitForSingleObject(p->process, 0) == WAIT_OBJECT_0;
  if (got != 1) return got ? STOP : false;
  DWORD code = 0;
  GetExitCodeProcess(p->process, &code);
  lock(&p->lock);
  p->code = code;
  p->ended = true;
  unlock(&p->lock);
  return true;
}
static void proc_kill(Proc* p, bool force) { (void)force; if (proc_wait(p, 0) != 1) TerminateProcess(p->process, 1); }
/* Writes the input and collects what the child writes, until it has closed its outputs and ended. False when time is up; then the
   call may be repeated. */
static int proc_talk(Proc* p, i64 ms) {
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  if (!p->talking) {
    p->talking = true;
    for (int i = 0; i < 3; i++) {
      if (p->fd[i] == NO_FD) continue;
      p->pump[i] = (Pump){ .h = p->fd[i], .to = i ? &p->got[i - 1] : NULL, .from = i ? NULL : p->input, .len = i ? 0 : p->input_len };
      p->fd[i] = NO_FD;
      if (!i && !p->input_len) { CloseHandle(p->pump[0].h); continue; }
      if (!i && !p->input) continue;
      pump_start(&p->pump[i]);
    }
  }
  for (int i = 0; i < 3; i++) {
    if (!p->pump[i].thread) continue;
    const int got = wait_object(p->pump[i].thread, ms < 0 ? INFINITE : (DWORD)MAX(end - now_ms(), 0));
    if (got != 1) return got ? STOP : false;
    CloseHandle(p->pump[i].thread);
    p->pump[i].thread = NULL;
  }
  return proc_wait(p, ms < 0 ? -1 : MAX(end - now_ms(), 0));
}
static void proc_free(Proc* p) {
  for (int i = 0; i < 3; i++) if (p->pump[i].thread) { TerminateProcess(p->process, 1); pump_stop(&p->pump[i]); }
  for (int i = 0; i < 3; i++) if (p->fd[i] != NO_FD) CloseHandle(p->fd[i]);
  CloseHandle(p->process);
  proc_drop(p);
}
#else
struct Proc {
  Fd fd[3];         /* our ends of the pipes, or NO_FD */
  Bytes got[2];     /* from stdout and stderr */
  char* input;
  i64 input_at, input_len, code, id;
  bool talking, ended;
  Lock lock;        /* of `code` and `ended`, and for as long as `id` must be that of our child; never held while waiting */
  Lock pipes;       /* of all the rest: one thread at a time talks with it */
};
static void proc_drop(Proc* p) { free(p->got[0].p); free(p->got[1].p); free(p->input); free(p); }
static u32 make_pipe(int fd[2]) {
#ifdef __APPLE__
  if (pipe(fd) != 0) return os_error();
  fcntl(fd[0], F_SETFD, FD_CLOEXEC);
  fcntl(fd[1], F_SETFD, FD_CLOEXEC);
  return 0;
#else
  return pipe2(fd, O_CLOEXEC) == 0 ? 0 : os_error();
#endif
}
/* The texts as an array of C strings that ends with NULL, in one piece of malloc memory */
static char** c_strings(CyListStr* l) {
  i64 n = CY_LEN(l), size = 0;
  for (i64 i = 0; i < n; i++) { no_nul(l->data[i]); size += cy_s_size(l->data[i]) + 1; }
  char** v = malloc((size_t)(n + 1) * sizeof(char*) + (size_t)size);
  if (!v) fail_memory();
  char* p = (char*)(v + n + 1);
  for (i64 i = 0; i < n; i++) {
    v[i] = p;
    memcpy(p, CY_S_DATA(l->data[i]), (size_t)cy_s_size(l->data[i]));
    p += cy_s_size(l->data[i]);
    *p++ = 0;
  }
  v[n] = NULL;
  return v;
}
static u32 proc_start(Proc* p, CyListStr* argv, const int how[3], CyS cwd, CyListStr* env) {
  char** args = c_strings(argv);
  char** vars = env ? c_strings(env) : env_now();
  int fd[3][2] = { { -1, -1 }, { -1, -1 }, { -1, -1 } }; /* [i][0] is read from, [i][1] is written to */
  u32 e = 0;
  posix_spawn_file_actions_t fa;
  posix_spawnattr_t at;
  sigset_t def;
  posix_spawn_file_actions_init(&fa);
  posix_spawnattr_init(&at);
  for (int i = 0; i < 3 && !e; i++) {
    if (how[i] == PIPED) {
      e = make_pipe(fd[i]);
      if (!e) posix_spawn_file_actions_adddup2(&fa, fd[i][i ? 1 : 0], i);
    } else if (how[i] == JOINED) posix_spawn_file_actions_adddup2(&fa, 1, i);
    else if (how[i] == NOWHERE) posix_spawn_file_actions_addopen(&fa, i, "/dev/null", i ? O_WRONLY : O_RDONLY, 0);
  }
#if !defined(__APPLE__) || __MAC_OS_X_VERSION_MIN_REQUIRED >= 101500
  if (cy_s_truth(cwd)) posix_spawn_file_actions_addchdir_np(&fa, os_path(cwd));
#endif
  pid_t pid = -1;
  if (!e) {
    sigemptyset(&def);
    sigaddset(&def, SIGPIPE);
    posix_spawnattr_setsigdefault(&at, &def);
    sigset_t none;
    sigemptyset(&none);
    posix_spawnattr_setsigmask(&at, &none); /* see cy_signals_block() */
    posix_spawnattr_setflags(&at, POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);
    e = (u32)posix_spawnp(&pid, args[0], &fa, &at, args, vars);
  }
  posix_spawnattr_destroy(&at);
  posix_spawn_file_actions_destroy(&fa);
  free(args);
  free(vars);
  for (int i = 0; i < 3; i++) {
    int theirs = fd[i][i ? 1 : 0], ours = fd[i][i ? 0 : 1];
    if (theirs >= 0) close(theirs);
    if (e && ours >= 0) close(ours);
    p->fd[i] = e ? NO_FD : ours;
  }
  p->id = pid;
  return e;
}
static int proc_wait(Proc* p, i64 ms) {
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  for (i64 nap = 1;; nap = MIN(nap * 2, 20)) {
    /* Whoever collects the child notes how it ended before anybody else can ask, and its number belongs to it until then */
    lock(&p->lock);
    if (!p->ended) {
      int status = 0;
      pid_t r;
      do r = waitpid((pid_t)p->id, &status, WNOHANG); while (r < 0 && errno == EINTR);
      if (r != 0) {
        p->code = r < 0 ? 0 : WIFEXITED(status) ? WEXITSTATUS(status) : -(i64)WTERMSIG(status);
        p->ended = true;
      }
    }
    const bool ended = p->ended;
    unlock(&p->lock);
    if (ended) return true;
    if (!ms || (ms > 0 && now_ms() >= end)) return false;
    if (signals_wait()) return STOP;
    if (ms > 0) poll(NULL, 0, (int)nap);
    else {
      siginfo_t info;
      waitid(P_PID, (id_t)p->id, &info, WEXITED | WNOWAIT); /* until it has ended, or a signal comes, or another thread has collected it */
    }
  }
}
static void proc_kill(Proc* p, bool force) {
  proc_wait(p, 0);
  lock(&p->lock);
  if (!p->ended) kill((pid_t)p->id, force ? SIGKILL : SIGTERM);
  unlock(&p->lock);
}
static int proc_talk(Proc* p, i64 ms) {
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  if (!p->talking) {
    p->talking = true;
    if (p->fd[0] >= 0) fcntl(p->fd[0], F_SETFL, O_NONBLOCK);
  }
  while (p->fd[0] >= 0 || p->fd[1] >= 0 || p->fd[2] >= 0) {
    if (p->fd[0] >= 0 && p->input_at == p->input_len) { close(p->fd[0]); p->fd[0] = -1; continue; }
    struct pollfd pf[3] = { { p->fd[0], POLLOUT, 0 }, { p->fd[1], POLLIN, 0 }, { p->fd[2], POLLIN, 0 } };
    int n = poll(pf, 3, ms < 0 ? -1 : (int)MIN(MAX(end - now_ms(), 0), INT_MAX));
    if (n < 0) { if (errno == EINTR) { if (signals_wait()) return STOP; continue; } break; }
    if (!n) return false;
    if (pf[0].fd >= 0 && pf[0].revents) {
      ssize_t k = write(p->fd[0], p->input + p->input_at, (size_t)MIN(p->input_len - p->input_at, IO_CAP));
      if (k > 0) p->input_at += k;
      else if (k < 0 && errno != EAGAIN && errno != EINTR) p->input_at = p->input_len; /* the child stopped reading */
    }
    for (int i = 1; i < 3; i++) {
      if (pf[i].fd < 0 || !pf[i].revents) continue;
      Bytes* b = &p->got[i - 1];
      ssize_t k = bytes_room(b) ? read(p->fd[i], b->p + b->len, (size_t)(b->cap - b->len)) : 0;
      if (k > 0) b->len += k;
      else if (k == 0 || errno != EINTR) { close(p->fd[i]); p->fd[i] = -1; }
    }
  }
  return proc_wait(p, ms < 0 ? -1 : MAX(end - now_ms(), 0));
}
/* Children that still run although nobody holds them. When they have ended, somebody has to ask for it, or they stay in the table of processes as zombies. Used with the
   table of handles locked. */
static pid_t* orphans;
static int norphans;
static void orphan(pid_t new) {
  int n = 0;
  for (int i = 0; i < norphans; i++) if (waitpid(orphans[i], NULL, WNOHANG) == 0) orphans[n++] = orphans[i];
  norphans = n;
  pid_t* more = new ? realloc(orphans, (size_t)(n + 1) * sizeof *more) : NULL;
  if (more) { orphans = more; orphans[norphans++] = new; }
}
static void proc_free(Proc* p) {
  for (int i = 0; i < 3; i++) if (p->fd[i] >= 0) close(p->fd[i]);
  if (!proc_wait(p, 0)) orphan((pid_t)p->id);
  proc_drop(p);
}
#endif

static i64 seconds_ms(f64 seconds) { return seconds < 0 ? -1 : seconds > 1e9 ? 1000000000000 : (i64)(seconds * 1000 + 0.999); }
static Proc* proc_new(CyListStr* argv, const int how[3], CyS cwd, CyListStr* env) {
  if (!CY_LEN(argv)) cy_raise(CY_E_VALUE, NULL, "empty command");
  cy_out_flush(); /* what the child prints comes after what we printed */
  Proc* p = calloc(1, sizeof(Proc));
  if (!p) fail_memory();
  p->fd[0] = p->fd[1] = p->fd[2] = NO_FD;
#ifdef CY_MT
  p->lock = p->pipes = (Lock)LOCK_INIT;
#endif
#ifndef _WIN32
  lock(&table.lock);
  if (norphans) orphan(0);
  unlock(&table.lock);
#endif
  u32 e = proc_start(p, argv, how, cwd, env);
  if (e && out_of_handles(e)) { /* forgotten ones may be waiting for the collector */
    cy_gc_collect();
    e = proc_start(p, argv, how, cwd, env);
  }
  if (!e) return p;
  free(p);
  if (cy_s_truth(cwd) && !cys_isdir(cwd)) fail_path(e, cwd, NULL);
  fail_path(e, argv->data[0], NULL);
}
i64 cys_run(CyListStr* argv, CyS stdin_text) {
  const bool feed = cy_s_has(stdin_text);
  const int how[3] = { feed ? PIPED : NOWHERE, PIPED, PIPED };
  Proc* p = proc_new(argv, how, CY_S_NONE, NULL);
  if (feed) { p->input = (char*)(uintptr_t)CY_S_DATA(stdin_text); p->input_len = cy_s_size(stdin_text); }
  while (proc_talk(p, -1) == STOP) {
    CyHandler h;
    if (CY_TRY(h)) { cy_signal_answer(); CY_POP(h); }
    else { p->input = NULL; proc_kill(p, true); proc_free(p); cy_throw(h.exc, NULL); }
  }
  p->input = NULL;
  KEEP(stdin_text.a);
  Run* run = !p->got[0].failed && !p->got[1].failed ? malloc(sizeof(Run)) : NULL;
  if (run) { *run = (Run){ p->code, p->got[0], p->got[1] }; p->got[0].p = p->got[1].p = NULL; }
  proc_free(p);
  if (!run) fail_memory();
  return handle_new(RUN_SLOT, run, NO_SOCK);
}
/* Starts a program and goes on. how_in, how_out, how_err: 0 as this program, 1 a pipe, 2 nowhere, 3 (stderr) where stdout goes.
   env: "NAME=value" texts, or NULL for the environment of this program. */
i64 cys_spawn(CyListStr* argv, i64 how_in, i64 how_out, i64 how_err, CyS cwd, CyListStr* env) {
  const int how[3] = { (int)how_in, (int)how_out, (int)how_err };
  return handle_new(PROC_SLOT, proc_new(argv, how, cwd, env), NO_SOCK);
}
static CY_COLD CY_NORET void fail_proc(void) { cy_raise(CY_E_VALUE, NULL, "invalid process handle"); }
#define WITH_PROC(h, p, ...) do { \
    Slot s_; \
    if (!slot_use(h, PROC_SLOT, &s_)) fail_proc(); \
    Proc* p = s_.run; \
    __VA_ARGS__ \
    slot_done(h, PROC_SLOT); \
  } while (0)
/* The pipe to stdin (0), from stdout (1) or stderr (2) as an open file; may be asked for once */
CyFile* cys_spawn_file(i64 h, i64 which) {
  static const char* names[3] = { "<stdin>", "<stdout>", "<stderr>" };
  Fd fd = NO_FD;
  WITH_PROC(h, p, { lock(&p->pipes); fd = p->fd[which]; p->fd[which] = NO_FD; unlock(&p->pipes); });
  if (fd == NO_FD) cy_raise(CY_E_VALUE, NULL, "the program was started without a pipe for this stream");
  CyFile* file = cy_alloc_final(sizeof(CyFile), CY_T_FILE);
  FileImpl* f = calloc(1, sizeof(FileImpl) + 16);
  if (!f) { close_fd(fd); fail_memory(); }
#ifdef CY_MT
  f->lock = (Lock)LOCK_INIT;
#endif
  strcpy(f->path, names[which]);
  strcpy(f->mode, which ? "r" : "w");
  f->r.fd = fd;
  f->open = true;
  f->readable = which != 0;
  f->writable = which == 0;
  file->impl = f;
  lock(&files.lock);
  f->next = files.first;
  if (f->next) f->next->prev = f;
  files.first = f;
  unlock(&files.lock);
  return file;
}
/* Waits for the end of the program; seconds < 0: as long as it takes. False when time is up */
bool cys_spawn_wait(i64 h, f64 seconds) {
  const i64 ms = seconds_ms(seconds), end = now_ms() + ms;
  for (;;) {
    int r = 0;
    WITH_PROC(h, p, r = proc_wait(p, ms <= 0 ? ms : MAX(end - now_ms(), 0)););
    if (r != STOP) return r;
    cy_signal_answer();
  }
}
/* The same while it gets `input` and everything that it writes into the pipes is collected for cys_spawn_got(); after a "false" the
   call may be repeated, the input counts only the first time. */
bool cys_spawn_talk(i64 h, CyListU8* input, f64 seconds) {
  const i64 ms = seconds_ms(seconds), end = now_ms() + ms;
  int r = 0;
  bool memory = true;
again:
  WITH_PROC(h, p, {
    lock(&p->pipes);
    if (!p->talking && input && CY_LEN(input)) {
      if ((p->input = malloc((size_t)CY_LEN(input)))) { memcpy(p->input, input->data, (size_t)CY_LEN(input)); p->input_len = CY_LEN(input); }
      else memory = false;
    }
    if (memory) r = proc_talk(p, ms <= 0 ? ms : MAX(end - now_ms(), 0));
    unlock(&p->pipes);
  });
  if (r == STOP) { cy_signal_answer(); goto again; }
  if (!memory) fail_memory();
  return r;
}
CyListU8* cys_spawn_got(i64 h, bool err) {
  CyListU8* l = NULL;
  WITH_PROC(h, p, { lock(&p->pipes); GUARDED(&p->pipes, l = list_u8_new(p->got[err].p ? p->got[err].p : "", p->got[err].len)); unlock(&p->pipes); });
  return l;
}
i64 cys_spawn_code(i64 h) { i64 r = 0; WITH_PROC(h, p, { lock(&p->lock); r = p->code; unlock(&p->lock); }); return r; }
i64 cys_spawn_pid(i64 h) { i64 r = 0; WITH_PROC(h, p, r = p->id;); return r; }
void cys_spawn_kill(i64 h, bool force) { WITH_PROC(h, p, proc_kill(p, force);); }
void cys_spawn_free(i64 h) {
  lock(&table.lock);
  Slot* s = slot_of(h, PROC_SLOT);
  if (s) slot_close(s);
  unlock(&table.lock);
}
static CY_COLD CY_NORET void fail_run(void) { cy_raise(CY_E_VALUE, NULL, "invalid process handle"); }
i64 cys_run_code(i64 h) {
  Slot s;
  if (!slot_use(h, RUN_SLOT, &s)) fail_run();
  i64 code = ((Run*)s.run)->code;
  slot_done(h, RUN_SLOT);
  return code;
}
static CyS run_text(i64 h, bool err) {
  Slot s;
  if (!slot_use(h, RUN_SLOT, &s)) fail_run();
  const Bytes* b = err ? &((Run*)s.run)->err : &((Run*)s.run)->out;
  CyS text = CY_S_NONE;
  CyHandler e;
  if (CY_TRY(e)) { text = text_new(b->p, b->len, NEWLINES); CY_POP(e); }
  slot_done(h, RUN_SLOT);
  if (!cy_s_has(text)) cy_throw(e.exc, NULL);
  return text;
}
CYS_TEXT_FN(cys_run_out, (i64 h), (h)) { return run_text(h, false); }
CYS_TEXT_FN(cys_run_err, (i64 h), (h)) { return run_text(h, true); }
void cys_run_free(i64 h) {
  lock(&table.lock);
  Slot* s = slot_of(h, RUN_SLOT);
  if (s) slot_close(s);
  unlock(&table.lock);
}

/* ------------------------------------------------------------------ TCP */

#ifdef _WIN32
/* ws2_32.dll is loaded by the first network call: linking it would slow down the start of every program. */
#define WS_FUNCTIONS(X) X(WSAStartup) X(WSAGetLastError) X(WSAIoctl) X(socket) X(connect) X(bind) X(listen) X(accept) X(send) \
  X(recv) X(shutdown) X(closesocket) X(ioctlsocket) X(select) X(WSARecv) X(setsockopt) X(getsockopt) X(getsockname) X(getpeername) X(sendto) X(recvfrom) X(getnameinfo) X(GetAddrInfoW) X(FreeAddrInfoW)
#define WS_FIELD(f) __typeof__(f)* f##_;
static struct { WS_FUNCTIONS(WS_FIELD) bool ready; } ws;
#define SK(f) ws.f##_
#define sock_error() ((u32)SK(WSAGetLastError)())
#define SOCK_AGAIN WSAEWOULDBLOCK
#define SOCK_PENDING WSAEWOULDBLOCK
#define SOCK_TIMEOUT WSAETIMEDOUT
#define SHUT_RDWR SD_BOTH
#define SHUT_WR SD_SEND
typedef ADDRINFOW AddrInfo;
static void net_init(void) {
  lock(&table.lock);
  if (!ws.ready) {
    HMODULE m = LoadLibraryExW(L"ws2_32.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    WSADATA d;
    bool ok = m != NULL;
#define WS_LOAD(f) if (ok) { ws.f##_ = (__typeof__(f)*)(void*)GetProcAddress(m, #f); ok = ws.f##_ != NULL; }
    WS_FUNCTIONS(WS_LOAD)
    ws.ready = ok && SK(WSAStartup)(MAKEWORD(2, 2), &d) == 0;
  }
  bool ready = ws.ready;
  unlock(&table.lock);
  if (!ready) cy_raise(CY_E_OS, NULL, "the network is not available");
}
static void sock_close(Sock s) { SK(closesocket)(s); }
static void sock_block(Sock s, bool block) { u_long on = !block; SK(ioctlsocket)(s, FIONBIO, &on); }
/* 1 ready, 0 timeout, -1 error, STOP a signal */
static int sock_wait_here(Sock s, bool write, i64 ms) {
  const bool looks = cy_on_main(); /* nothing ends select(): the main thread looks for signals now and then */
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  for (;;) {
    if (looks && signals_wait()) return STOP;
    const i64 left = ms < 0 ? -1 : MAX(end - now_ms(), 0), part = looks && (left < 0 || left > TICK_MS) ? TICK_MS : left;
    fd_set ready = { 1, { s } }, failed = { 1, { s } };
    struct timeval tv = { (long)(part / 1000), (long)(part % 1000 * 1000) };
    const int n = SK(select)(0, write ? NULL : &ready, write ? &ready : NULL, write ? &failed : NULL, part < 0 ? NULL : &tv);
    if (n || part == left) return n > 0 ? 1 : n;
  }
}
/* Around a call that may block: on_console() ends it when the main thread is in it. */
static void sock_enter(Sock s) { if (cy_on_main()) __atomic_store_n(&main_socket, s, __ATOMIC_SEQ_CST); }
static void sock_leave(void) { if (cy_on_main()) __atomic_store_n(&main_socket, INVALID_SOCKET, __ATOMIC_SEQ_CST); }
#else
#define SK(f) f
#define sock_error() ((u32)errno)
#define SOCK_AGAIN EAGAIN
#define SOCK_PENDING EINPROGRESS
#define SOCK_TIMEOUT ETIMEDOUT
typedef struct addrinfo AddrInfo;
static void net_init(void) { }
static void sock_close(Sock s) { close(s); }
static void sock_block(Sock s, bool block) {
  int f = fcntl(s, F_GETFL);
  fcntl(s, F_SETFL, block ? f & ~O_NONBLOCK : f | O_NONBLOCK);
}
static int sock_wait_here(Sock s, bool write, i64 ms) {
  struct pollfd p = { s, write ? POLLOUT : POLLIN, 0 };
  int n;
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  while ((n = poll(&p, 1, ms < 0 ? -1 : (int)MIN(MAX(end - now_ms(), 0), INT_MAX))) < 0 && errno == EINTR) if (signals_wait()) return STOP;
  return n > 0 ? 1 : n;
}
static void sock_enter(Sock s) { (void)s; } /* a signal ends the call by itself */
static void sock_leave(void) { }
#endif
#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif
int (*cy_socket_hook)(i64 socket, bool write, i64 ms);
typedef int (*SocketHook)(i64, bool, i64);
static SocketHook socket_hook(void) { return __atomic_load_n(&cy_socket_hook, __ATOMIC_ACQUIRE); }
static int sock_wait(Sock s, bool write, i64 ms) {
  const SocketHook hook = socket_hook();
  if (CY_UNLIKELY(hook != NULL)) {
    int n = hook((i64)s, write, ms);
    if (n != -2) return n;
  }
  return sock_wait_here(s, write, ms);
}
/* For the scheduler of fibers: which of the sockets are ready? Waits for the first one, or until time is up (seconds < 0: never). The
   sockets are those that the hook got; writes[i] is 1 for a fiber that wants to write to sockets[i]. Gives a 1 for each that is ready.
   Without sockets it sleeps. */
CyListU8* cys_fiber_poll(void* list, CyListU8* writes, f64 seconds) {
  const ListI64* sockets = list;
  i64 n = CY_LEN(sockets), ms = seconds < 0 ? -1 : (i64)(seconds * 1000 + 0.999);
  char none[1] = { 0 };
  if (!n) { nap(seconds < 0 ? 0 : seconds); return list_u8_new(none, 0); }
  char* zero = calloc(1, (size_t)n);
  if (!zero) fail_memory();
  CyListU8* out = list_u8_new(zero, n);
  free(zero);
#ifdef _WIN32
  /* select() takes 64 sockets at a time; more of them are asked in turns */
  const i64 end = ms < 0 ? 0 : now_ms() + ms;
  for (bool any = false;;) {
    for (i64 at = 0; at < n; at += 64) {
      fd_set r = { 0, { 0 } }, w = { 0, { 0 } }, x = { 0, { 0 } };
      for (i64 i = at; i < MIN(n, at + 64); i++) {
        Sock s = (Sock)sockets->data[i];
        if (writes->data[i]) { w.fd_array[w.fd_count++] = s; x.fd_array[x.fd_count++] = s; } else r.fd_array[r.fd_count++] = s;
      }
      i64 left = n > 64 ? 5 : MIN(ms < 0 ? 1000 : MAX(end - now_ms(), 0), cy_on_main() ? TICK_MS : 1000);
      struct timeval tv = { (long)(left / 1000), (long)(left % 1000 * 1000) };
      if (SK(select)(0, r.fd_count ? &r : NULL, w.fd_count ? &w : NULL, x.fd_count ? &x : NULL, &tv) == 0) continue;
      for (i64 i = at; i < MIN(n, at + 64); i++) {
        Sock s = (Sock)sockets->data[i];
        bool ready = false;
        for (u32 k = 0; k < r.fd_count && !writes->data[i]; k++) ready |= r.fd_array[k] == s;
        for (u32 k = 0; k < w.fd_count && writes->data[i]; k++) ready |= w.fd_array[k] == s;
        for (u32 k = 0; k < x.fd_count && writes->data[i]; k++) ready |= x.fd_array[k] == s;
        if (ready) { out->data[i] = 1; any = true; }
      }
    }
    if (any || (ms >= 0 && now_ms() >= end) || signals_wait()) return out;
  }
#else
  struct pollfd* p = malloc((size_t)n * sizeof *p);
  if (!p) fail_memory();
  for (i64 i = 0; i < n; i++) p[i] = (struct pollfd){ (int)sockets->data[i], writes->data[i] ? POLLOUT : POLLIN, 0 };
  int k;
  do k = poll(p, (nfds_t)n, ms < 0 ? -1 : (int)MIN(ms, INT_MAX)); while (k < 0 && errno == EINTR && !signals_wait());
  for (i64 i = 0; i < n && k > 0; i++) out->data[i] = p[i].revents != 0;
  free(p);
  return out;
#endif
}

static CY_COLD CY_NORET void fail_net(Failure f, CyS host, i64 port) {
  bool v6 = cy_s_size(host) && memchr(CY_S_DATA(host), ':', (size_t)cy_s_size(host));
  cy_raise(f.kind, NULL, "[Errno %d] %s: '%s%.*s%s:%lld'", f.number, f.text, v6 ? "[" : "", (int)MIN(cy_s_size(host), 1024), CY_S_DATA(host),
           v6 ? "]" : "", (long long)port);
}
static AddrInfo* resolve(CyS host, i64 port, int family, bool listen) {
  if (port < 0 || port > 65535) cy_raise(CY_E_VALUE, NULL, "port must be 0-65535");
  AddrInfo hints = { .ai_family = family, .ai_socktype = SOCK_STREAM, .ai_protocol = IPPROTO_TCP, .ai_flags = listen ? AI_PASSIVE : 0 };
  AddrInfo* list = NULL;
  int e;
#ifdef _WIN32
  wchar_t service[8];
  _snwprintf(service, 8, L"%d", (int)port);
  e = SK(GetAddrInfoW)(cy_s_truth(host) ? widen(host) : listen ? NULL : L"localhost", service, &hints, &list);
  char buf[256];
  if (e && !(listen && family == AF_INET6)) fail_net(failure((u32)e, buf), host, port);
#else
  char service[8];
  snprintf(service, sizeof service, "%d", (int)port);
  e = getaddrinfo(cy_s_size(host) ? os_path(host) : listen ? NULL : "localhost", service, &hints, &list);
  char words[256];
  if (e == EAI_SYSTEM) error_words(errno, words);
  if (e && !(listen && family == AF_INET6)) fail_net((Failure){ e, CY_E_OS, e == EAI_SYSTEM ? words : gai_strerror(e) }, host, port);
#endif
  return e ? NULL : list;
}
static void resolve_free(AddrInfo* a) {
#ifdef _WIN32
  if (a) SK(FreeAddrInfoW)(a);
#else
  if (a) freeaddrinfo(a);
#endif
}
#ifdef _WIN32
#define SOCK_NONE_LEFT(e) ((e) == WSAEMFILE || (e) == WSAENOBUFS)
#else
#define SOCK_NONE_LEFT(e) ((e) == EMFILE || (e) == ENFILE)
#endif
static Sock sock_make(const AddrInfo* a) {
#if defined(_WIN32) || defined(__APPLE__)
  Sock s = SK(socket)(a->ai_family, a->ai_socktype, a->ai_protocol);
#else
  Sock s = socket(a->ai_family, a->ai_socktype | SOCK_CLOEXEC, a->ai_protocol);
#endif
#ifdef _WIN32
  if (s != NO_SOCK) SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0);
#endif
#ifdef __APPLE__
  int on = 1;
  if (s != NO_SOCK) { fcntl(s, F_SETFD, FD_CLOEXEC); setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on); }
#endif
  return s;
}
static Sock sock_open(const AddrInfo* a) {
  Sock s = sock_make(a);
  if (s != NO_SOCK || !SOCK_NONE_LEFT(sock_error())) return s;
  cy_gc_collect(); /* forgotten ones may be waiting for the collector */
  return sock_make(a);
}
static void sock_flag(Sock s, int level, int name, int value) {
  SK(setsockopt)(s, level, name, (const char*)&value, sizeof value);
}
static void sock_timeout(Sock s, f64 seconds) {
#ifdef _WIN32
  DWORD t = seconds > 4e6 ? 0 : (DWORD)ceil(seconds * 1e3);
#else
  struct timeval t = { (time_t)MIN(seconds, 1e9), (suseconds_t)((seconds - floor(seconds)) * 1e6) };
  if (seconds > 0 && !t.tv_sec && !t.tv_usec) t.tv_usec = 1;
#endif
  SK(setsockopt)(s, SOL_SOCKET, SO_RCVTIMEO, (const char*)&t, sizeof t);
  SK(setsockopt)(s, SOL_SOCKET, SO_SNDTIMEO, (const char*)&t, sizeof t);
}
#define SOCK_STOPPED 0xFFFFFFF0u
static u32 connect_one(Sock s, const AddrInfo* a, f64 deadline) {
#ifdef _WIN32
  /* A refused connection to this machine is retried for two seconds by default, which delays the step from ::1 to 127.0.0.1. */
  const u8* addr = a->ai_family == AF_INET6 ? (const u8*)&((struct sockaddr_in6*)a->ai_addr)->sin6_addr
                                            : (const u8*)&((struct sockaddr_in*)a->ai_addr)->sin_addr;
  static const u8 loop6[16] = { [15] = 1 };
  if (a->ai_family == AF_INET6 ? !memcmp(addr, loop6, 16) : addr[0] == 127) {
    TCP_INITIAL_RTO_PARAMETERS rto = { TCP_INITIAL_RTO_UNSPECIFIED_RTT, TCP_INITIAL_RTO_NO_SYN_RETRANSMISSIONS };
    DWORD got;
    SK(WSAIoctl)(s, SIO_TCP_INITIAL_RTO, &rto, sizeof rto, NULL, 0, &got, NULL, NULL);
  }
  const bool local = a->ai_family == AF_INET6 ? !memcmp(addr, loop6, 16) : addr[0] == 127;
  if (local) return SK(connect)(s, a->ai_addr, (socklen_t)a->ai_addrlen) ? sock_error() : 0; /* at once, without a timer tick */
#endif
  sock_block(s, false);
  u32 e = 0;
  if (SK(connect)(s, a->ai_addr, (socklen_t)a->ai_addrlen) != 0) {
    e = sock_error();
    if (e == SOCK_PENDING) {
      f64 left = deadline ? (deadline - cys_time_mono()) * 1e3 : -1;
      int n = deadline && left <= 0 ? 0 : sock_wait(s, true, deadline ? (i64)ceil(MIN(left, 1e9)) : -1);
      int code = 0;
      socklen_t size = sizeof code;
      if (n == STOP) e = SOCK_STOPPED;
      else if (n > 0) e = SK(getsockopt)(s, SOL_SOCKET, SO_ERROR, (char*)&code, &size) ? sock_error() : (u32)code;
      else e = n ? sock_error() : SOCK_TIMEOUT;
    }
  }
  sock_block(s, true);
  return e;
}
i64 cys_tcp_connect(CyS host, i64 port, f64 timeout) {
  net_init();
  AddrInfo* list = resolve(host, port, AF_UNSPEC, false);
  f64 deadline = timeout > 0 ? cys_time_mono() + timeout : 0;
  Sock s = NO_SOCK;
  u32 e = SOCK_TIMEOUT;
  for (int tries = 0;; tries++) {
    for (AddrInfo* a = list; a; a = a->ai_next) {
      s = sock_open(a);
      e = s == NO_SOCK ? sock_error() : connect_one(s, a, deadline);
      if (!e) break;
      if (s != NO_SOCK) sock_close(s);
      s = NO_SOCK;
      if (e == SOCK_STOPPED) break;
    }
#ifdef _WIN32
    /* A server on this machine whose queue is full for a moment refuses, too. */
    if (e != WSAECONNREFUSED || tries >= 5) break;
    Sleep(10u << tries);
#else
    break;
#endif
  }
  resolve_free(list);
  char buf[256];
  if (e == SOCK_STOPPED) {
    cy_signal_answer();
    if (deadline && (timeout = deadline - cys_time_mono()) <= 0) fail_net(failure(SOCK_TIMEOUT, buf), host, port);
    return cys_tcp_connect(host, port, timeout);
  }
  if (s == NO_SOCK) fail_net(failure(e, buf), host, port);
  sock_flag(s, IPPROTO_TCP, TCP_NODELAY, 1);
  if (timeout > 0) sock_timeout(s, timeout);
  return handle_new(SOCK_SLOT, NULL, s);
}
#ifdef _WIN32
#define LISTEN_BACKLOG(n) (-(int)((n) < 1 ? 1024 : (n) < 200 ? 200 : MIN((n), 65535))) /* SOMAXCONN_HINT: a plain number is cut to 200 */
#else
#define LISTEN_BACKLOG(n) ((int)((n) < 1 ? 1024 : MIN((n), 65535)))
#endif
static Sock listen_on(const AddrInfo* list, int family, i64 backlog, u32* e) {
  for (const AddrInfo* a = list; a; a = a->ai_next) {
    if (family && a->ai_family != family) continue;
    Sock s = sock_open(a);
    if (s == NO_SOCK) { *e = sock_error(); continue; }
#ifdef _WIN32
    sock_flag(s, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, 1); /* otherwise another program could take over the port */
#else
    sock_flag(s, SOL_SOCKET, SO_REUSEADDR, 1);
#endif
    if (a->ai_family == AF_INET6) sock_flag(s, IPPROTO_IPV6, IPV6_V6ONLY, 0);
    if (SK(bind)(s, a->ai_addr, (socklen_t)a->ai_addrlen) == 0 && SK(listen)(s, LISTEN_BACKLOG(backlog)) == 0) {
      sock_block(s, false);
      return s;
    }
    *e = sock_error();
    sock_close(s);
  }
  return NO_SOCK;
}
#ifndef _WIN32
/* A program begins with room for few open files, often 1024, and may have more when it asks. A server needs one for every client. */
static void more_files(void) {
  struct rlimit r;
  if (getrlimit(RLIMIT_NOFILE, &r)) return;
  const rlim_t have = r.rlim_cur;
  for (rlim_t n = MIN(r.rlim_max, 1 << 16); n > have; n /= 2) { /* macOS refuses more than a limit of its own */
    r.rlim_cur = n;
    if (!setrlimit(RLIMIT_NOFILE, &r)) return;
  }
}
#endif
i64 cys_tcp_listen(CyS host, i64 port, i64 backlog) {
  net_init();
#ifndef _WIN32
  more_files();
#endif
  u32 e = SOCK_TIMEOUT;
  Sock s = NO_SOCK;
  if (!cy_s_truth(host)) { /* one IPv6 socket serves both protocols */
    AddrInfo* list = resolve(host, port, AF_INET6, true);
    s = listen_on(list, 0, backlog, &e);
    resolve_free(list);
  }
  if (s == NO_SOCK) { /* a name such as localhost listens on its IPv4 address when it has one */
    AddrInfo* list = resolve(host, port, cy_s_truth(host) ? AF_UNSPEC : AF_INET, true);
    s = listen_on(list, AF_INET, backlog, &e);
    if (s == NO_SOCK) s = listen_on(list, AF_INET6, backlog, &e);
    resolve_free(list);
  }
  char buf[256];
  if (s == NO_SOCK) fail_net(failure(e, buf), host, port);
  return handle_new(SOCK_SLOT, NULL, s);
}
static Sock sock_use(i64 h) {
  Slot s;
  if (!slot_use(h, SOCK_SLOT, &s)) cy_raise(CY_E_OS, NULL, "the socket is closed");
  return s.sock;
}
static bool sock_closed(i64 h) {
  return slot_state(slot_at(h)) & SLOT_CLOSED; /* it is in use, so the place is still that of this handle */
}
static CY_COLD CY_NORET void fail_sock(bool closed, u32 e) {
  if (closed) cy_raise(CY_E_OS, NULL, "the socket is closed");
  fail_os(e == SOCK_AGAIN ? SOCK_TIMEOUT : e, NULL);
}
i64 cys_tcp_accept(i64 listener) {
  Sock l = sock_use(listener), s = NO_SOCK;
  u32 e = 0;
  bool again = false;
  bool known = socket_hook() == NULL; /* when many come at once the next one is there already: ask for it at once, unless other fibers want to run */
  while (!sock_closed(listener)) { /* closing a listener does not wake a waiting accept everywhere, so look now and then */
    int n = known ? 1 : sock_wait(l, false, 100);
    known = false;
    if (n == STOP) {
      slot_done(listener, SOCK_SLOT);
      cy_signal_answer();
      l = sock_use(listener);
      continue;
    }
    if (n < 0) { e = sock_error(); break; }
    if (!n) continue;
#if defined(_WIN32) || defined(__APPLE__)
    s = SK(accept)(l, NULL, NULL);
#else
    s = accept4(l, NULL, NULL, SOCK_CLOEXEC);
#endif
    if (s != NO_SOCK) break;
    e = sock_error();
    if (SOCK_NONE_LEFT(e) && !again) { /* forgotten ones may be waiting for the collector */
      again = true;
      cy_gc_collect();
      continue;
    }
    /* another thread took the connection, or the peer has gone already */
#ifdef _WIN32
    if (e != WSAEWOULDBLOCK && e != WSAECONNRESET) break;
#else
    if (e != EAGAIN && e != EWOULDBLOCK && e != ECONNABORTED && e != EINTR) break;
#endif
  }
  bool closed = slot_done(listener, SOCK_SLOT);
  if (s == NO_SOCK) fail_sock(closed, e);
#ifdef _WIN32
  SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0);
#endif
  sock_block(s, true);
  sock_flag(s, IPPROTO_TCP, TCP_NODELAY, 1);
  return handle_new(SOCK_SLOT, NULL, s);
}
/* The time set with cys_tcp_timeout() in milliseconds, -1 for none */
static i64 sock_limit(Sock s, bool write) {
#ifdef _WIN32
  DWORD ms = 0;
#else
  struct timeval ms = { 0, 0 };
#endif
  socklen_t size = sizeof ms;
  SK(getsockopt)(s, SOL_SOCKET, write ? SO_SNDTIMEO : SO_RCVTIMEO, (char*)&ms, &size);
#ifdef _WIN32
  return ms ? (i64)ms : -1;
#else
  return ms.tv_sec || ms.tv_usec ? (i64)ms.tv_sec * 1000 + ms.tv_usec / 1000 : -1;
#endif
}
/* Other fibers may run until the socket is ready. 0 when the time set with cys_tcp_timeout() is up, STOP when a signal came. */
static int fiber_ready(Sock s, bool write) {
  const SocketHook hook = socket_hook();
  if (CY_LIKELY(hook == NULL)) return 1;
  const i64 limit = sock_limit(s, write);
  const int n = hook((i64)s, write, limit);
  /* This thread has no fibers. recv() waits by itself; the socket of a sender does not, see below. */
  return n != -2 ? n : write ? sock_wait_here(s, write, limit) : 1;
}
static i64 send_two(Sock s, const char* p, i64 n, const char* q, i64 m, bool stay) { /* stay: give up instead of waiting for room */
#ifndef _WIN32
  const int how = MSG_NOSIGNAL | (stay ? MSG_DONTWAIT : 0);
  if (m > 0 && n < 1 << 20) {
    struct iovec v[2] = { { (void*)(uintptr_t)p, (size_t)n }, { (void*)(uintptr_t)q, (size_t)MIN(m, 1 << 20) } };
    return sendmsg(s, &(struct msghdr){ .msg_iov = v, .msg_iovlen = 2 }, how);
  }
#else
  (void)q; (void)m; (void)stay; /* see send_stays() */
  const int how = 0;
#endif
  return SK(send)(s, p, (int)MIN(n, 1 << 20), how);
}
/* Windows knows this only as a state of the socket. A reader in another thread then gets WSAEWOULDBLOCK, and waits: see not_yet(). */
static void send_stays(Sock s, bool on) {
#ifdef _WIN32
  sock_block(s, !on);
#else
  (void)s; (void)on;
#endif
}
/* Did recv() give up because another thread is sending on this socket? Then this one has waited now: 1 try again, 0 time is up, STOP a signal. -2: it was something else */
static int not_yet(Sock s, u32 e, i64* end) {
#ifdef _WIN32
  if (e != WSAEWOULDBLOCK) return -2; /* (time that is up is WSAETIMEDOUT) */
  const i64 limit = sock_limit(s, false);
  if (limit >= 0 && !*end) *end = now_ms() + limit;
  return sock_wait_here(s, false, limit < 0 ? -1 : MAX(*end - now_ms(), 0));
#else
  (void)s; (void)e; (void)end;
  return -2;
#endif
}
/* n > 0 bytes at p, and m bytes at q behind them */
static void tcp_send(i64 h, const char* p, i64 n, const char* q, i64 m) {
  Sock s = sock_use(h);
  u32 e = 0;
  const bool turns = socket_hook() != NULL; /* the reader may be a fiber of this thread: never block while the buffer is full */
  if (turns) send_stays(s, true);
  while (n > 0) {
    sock_enter(s);
    i64 k = send_two(s, p, n, q, m, turns);
    if (k < 0) {
      e = sock_error();
      sock_leave();
      int go = 1;
      if (turns && e == SOCK_AGAIN) {
        go = fiber_ready(s, true);
        e = go ? 0 : SOCK_TIMEOUT;
        if (go == 1) continue;
      }
      if (SIGNALLED()) {
        if (turns) send_stays(s, false);
        slot_done(h, SOCK_SLOT);
        cy_signal_answer();
        s = sock_use(h);
        if (turns) send_stays(s, true);
        e = 0;
        continue;
      }
      if (go < 0) { e = 0; continue; }
#ifndef _WIN32
      if (e == EINTR) { e = 0; continue; }
#endif
      break;
    }
    if (k >= n) { p = q + (m > 0 ? k - n : 0); n = m - (k - n); q = NULL; m = 0; }
    else { p += k; n -= k; }
  }
  sock_leave();
  if (turns) send_stays(s, false);
  bool closed = slot_done(h, SOCK_SLOT);
  if (e) fail_sock(closed, e);
}
void cys_tcp_send(i64 h, CyListU8* data) {
  tcp_send(h, (const char*)data->data, CY_LEN(data), NULL, 0);
  KEEP(data);
}
/* For std/http.cyp: the Date header of an answer, as datetime.utcnow().strftime("Date: %a, %d %b %Y %H:%M:%S GMT\r\n") makes it. It is worked out once a second in
   each thread: made anew for every answer, the date alone was a third of what the server does itself. (It lies in cy_th because Windows emulates __thread with slow calls.) */
static int http_date(const char** text) {
  static const char* const DAY[] = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
  static const char* const MONTH[] = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
  const time_t now = time(NULL);
  if ((i64)now != cy_th.date_at || !cy_th.date_n) {
    struct tm t;
#ifdef _WIN32
    if (gmtime_s(&t, &now)) memset(&t, 0, sizeof t);
#else
    if (!gmtime_r(&now, &t)) memset(&t, 0, sizeof t);
#endif
    const int n = snprintf(cy_th.date, sizeof cy_th.date, "Date: %s, %02d %s %04d %02d:%02d:%02d GMT\r\n", DAY[t.tm_wday], t.tm_mday, MONTH[t.tm_mon], t.tm_year + 1900, t.tm_hour, t.tm_min, t.tm_sec);
    cy_th.date_n = MIN(n, (int)sizeof cy_th.date - 1);
    cy_th.date_at = (i64)now;
  }
  *text = cy_th.date;
  return cy_th.date_n;
}
CyR cys_http_date(void) {
  const char* line;
  const int n = http_date(&line);
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_lit(&sb, line, n);
  return cy_r(cy_sb_finish(&sb));
}
/* An answer in one piece: the status line and the headers, the date if asked for, an empty line, the body. A small one travels in one packet, and a large body is not copied. */
void cys_http_send(i64 h, CyS head, bool date, CyListU8* body) {
  const char* line = NULL;
  const i64 nh = cy_s_size(head), nd = date ? http_date(&line) : 0, first = nh + nd + 2, nb = CY_LEN(body);
  char few[4096], *all = first <= (i64)sizeof few ? few : malloc((size_t)first);
  if (!all) fail_memory();
  memcpy(all, CY_S_DATA(head), (size_t)nh);
  if (nd) memcpy(all + nh, line, (size_t)nd);
  memcpy(all + nh + nd, "\r\n", 2);
  if (all != few) { /* far more headers than any program has */
    CyHandler f;
    if (!CY_TRY(f)) { free(all); cy_throw(f.exc, NULL); }
    tcp_send(h, all, first, (const char*)body->data, nb);
    CY_POP(f);
    free(all);
  } else if (first + nb <= (i64)sizeof few) {
    memcpy(few + first, body->data, (size_t)nb);
    tcp_send(h, few, first + nb, NULL, 0);
  } else tcp_send(h, few, first, (const char*)body->data, nb);
  KEEP(body);
}
/* For the crowd of a server (thread.c), which knows the socket itself. What is there, without waiting: > 0 bytes, 0: the end, -1: nothing now, -2: the connection is broken.
   (Only Linux is asked without waiting; the others have said just now that there is something.) */
i64 cy_sock_recv(i64 socket, char* p, i64 n) {
#ifdef __linux__
  const int flags = MSG_DONTWAIT;
#else
  const int flags = 0;
#endif
  for (;;) {
    const i64 k = SK(recv)((Sock)socket, p, (int)n, flags);
    if (k >= 0) return k;
    const u32 e = sock_error();
#ifndef _WIN32
    if (e == EINTR) continue;
#endif
    return e == SOCK_AGAIN ? -1 : -2;
  }
}
#ifdef __linux__
i64 cy_sock_send(i64 socket, const char* p, i64 n) { /* -1: the client has to read first, -2: broken */
  for (;;) {
    const i64 k = send((int)socket, p, (size_t)n, MSG_NOSIGNAL | MSG_DONTWAIT);
    if (k >= 0) return k;
    if (errno != EINTR) return errno == EAGAIN || errno == EWOULDBLOCK ? -1 : -2;
  }
}
void cy_sock_end(i64 socket) { shutdown((int)socket, SHUT_WR); }
/* cys_http_send() that never waits. What the client does not take now is returned as a copy of *left bytes; NULL: all of it has gone. */
char* cy_http_send_now(i64 socket, CyS head, bool date, CyListU8* body, i64* left) {
  const char* line = NULL;
  const i64 nh = cy_s_size(head), nd = date ? http_date(&line) : 0, first = nh + nd + 2, nb = CY_LEN(body), all = first + nb;
  char few[4096], *top = first <= (i64)sizeof few ? few : malloc((size_t)first), *rest = NULL;
  if (!top) fail_memory();
  memcpy(top, CY_S_DATA(head), (size_t)nh);
  if (nd) memcpy(top + nh, line, (size_t)nd);
  memcpy(top + nh + nd, "\r\n", 2);
  const bool one = all <= (i64)sizeof few;
  if (one && nb) memcpy(few + first, body->data, (size_t)nb); /* an empty list has no data */
  i64 at = 0;
  int e = 0;
  while (at < all) {
    i64 k;
    if (one) k = send((int)socket, few + at, (size_t)(all - at), MSG_NOSIGNAL | MSG_DONTWAIT);
    else {
      const i64 a = MIN(at, first), b = at - a;
      struct iovec v[2] = { { top + a, (size_t)(first - a) }, { (char*)body->data + b, (size_t)(nb - b) } };
      const int skip = a == first;
      k = sendmsg((int)socket, &(struct msghdr){ .msg_iov = v + skip, .msg_iovlen = (size_t)(2 - skip) }, MSG_NOSIGNAL | MSG_DONTWAIT);
    }
    if (k >= 0) { at += k; continue; }
    if (errno == EINTR) continue;
    if (errno != EAGAIN && errno != EWOULDBLOCK) e = errno;
    break;
  }
  if (!e && at < all && (rest = malloc((size_t)(all - at))) != NULL) {
    const i64 a = MIN(at, first);
    memcpy(rest, top + a, (size_t)(first - a));
    memcpy(rest + (first - a), (const char*)body->data + (at - a), (size_t)(nb - (at - a)));
    *left = all - at;
  }
  if (top != few) free(top);
  if (e) fail_sock(false, (u32)e);
  if (at < all && !rest) fail_memory();
  KEEP(body);
  return rest;
}
#endif
CyListU8* cy_list_bytes(const char* p, i64 n) { return list_u8_new(p, n); }
static CyListU8* tcp_recv(i64 h, i64 max, int flags) {
  if (max <= 0) cy_raise(CY_E_VALUE, NULL, "the size to receive must be positive");
  max = MIN(max, IO_CAP); /* more than this at a time gains nothing, and a big list for every small message costs a lot */
  char buf[max]; /* Windows touches all of it: a thread that waits for a small message should ask for little */
  Sock s = sock_use(h);
  i64 n, end = 0;
  u32 e = 0;
  for (;;) {
    const int go = fiber_ready(s, false);
    if (!go) { n = -1; e = SOCK_TIMEOUT; break; }
    if (go != STOP) {
      sock_enter(s);
      n = SK(recv)(s, buf, (int)max, flags);
      e = n < 0 ? sock_error() : 0;
      sock_leave();
      if (n >= 0) break;
#ifdef __linux__
      if (flags && (e == EAGAIN || e == EWOULDBLOCK)) { slot_done(h, SOCK_SLOT); return NULL; }
#endif
      const int late = not_yet(s, e, &end);
      if (late == 1) continue;
      if (!late) { e = SOCK_TIMEOUT; break; }
    }
    if (SIGNALLED()) {
      slot_done(h, SOCK_SLOT);
      cy_signal_answer();
      s = sock_use(h);
      continue;
    }
    if (go == STOP) continue;
#ifndef _WIN32
    if (e == EINTR) continue;
#endif
    break;
  }
  bool closed = slot_done(h, SOCK_SLOT);
  if (n < 0) fail_sock(closed, e);
  return list_u8_new(buf, n);
}
CyListU8* cys_tcp_recv(i64 h, i64 max) { return tcp_recv(h, max, 0); }
/* For a server that was told of something to read. On Linux that may be old news (see `struct Guest` in thread.c): NULL when nothing is there. */
CyListU8* cys_tcp_recv_now(i64 h, i64 max) {
#ifdef __linux__
  return tcp_recv(h, max, MSG_DONTWAIT);
#else
  return tcp_recv(h, max, 0);
#endif
}
/* With the table locked */
static void slot_close(Slot* s) {
  const u64 w = __atomic_fetch_or(&s->state, SLOT_CLOSED, __ATOMIC_ACQ_REL);
  if (w & SLOT_CLOSED) return; /* closed already: the last one that uses it frees the place */
  if (!(u32)w) slot_free(s);
  else if (s->kind == SOCK_SLOT) { /* end the blocked call; that call then closes the socket */
    SK(shutdown)(s->sock, SHUT_RDWR);
#ifdef _WIN32
    CancelIoEx((HANDLE)s->sock, NULL); /* here a shutdown stops only later calls */
#endif
  }
}
void cys_tcp_close(i64 h) {
  lock(&table.lock);
  Slot* s = slot_of(h, SOCK_SLOT);
  if (s) slot_close(s);
  unlock(&table.lock);
}
bool cys_tcp_poll(i64 h, f64 seconds) {
  const i64 ms = seconds < 0 ? -1 : (i64)ceil(MIN(seconds, 1e9) * 1e3), end = now_ms() + ms;
  for (;;) {
    Sock s = sock_use(h);
    int n = sock_wait(s, false, ms <= 0 ? ms : MAX(end - now_ms(), 0));
    u32 e = n < 0 && n != STOP ? sock_error() : 0;
    bool closed = slot_done(h, SOCK_SLOT);
    if (n == STOP) { cy_signal_answer(); continue; }
    if (n < 0) fail_sock(closed, e);
    return n > 0;
  }
}
void cys_tcp_timeout(i64 h, f64 seconds) {
  sock_timeout(sock_use(h), seconds > 0 ? seconds : 0);
  slot_done(h, SOCK_SLOT);
}
#ifdef _WIN32
/* For thread.c: the completion port of the socket gets `told` as soon as there is something to read, the end of the stream included. A receive of no bytes takes nothing away. */
bool cy_sock_tell(i64 socket, void* told) {
  WSABUF none = { 0, NULL };
  DWORD flags = 0;
  return SK(WSARecv)((Sock)socket, &none, 1, NULL, &flags, told, NULL) == 0 || sock_error() == WSA_IO_PENDING;
}
#endif
/* A server takes a client: from now on it holds the socket open, whatever becomes of the objects of the library, until it closes it or lets go of it with cy_guest_gone().
   Returns the number that the system knows the socket by. */
i64 cys_tcp_guest(i64 h) {
  const Sock s = sock_use(h);
  lock(&table.lock);
  Slot* const p = slot_of(h, SOCK_SLOT);
  if (!p->guest) { p->guest = true; p->owners++; }
  unlock(&table.lock);
  slot_done(h, SOCK_SLOT);
  return (i64)s;
}
/* How many files, sockets and child processes objects of this thread hold open. The clients of a server are left out: it closes them itself, and each time that one comes back
   he brings another cell for the same socket. */
static bool owner_no_guest(const void* cell) { return owner_open(cell) && !slot_at(((const CyOwner*)cell)->handle)->guest; }
static bool holds_open(const void* obj) {
  const u32 tid = ((const CyObj*)obj)->tid;
  if (tid == CY_T_OWNER) return owner_no_guest(obj);
  return tid == CY_T_FILE && !cys_file_closed((CyFile*)(uintptr_t)obj);
}
u32 cys_left_open(void) {
  if (!cy_finals_to_ask()) return 0;
  lock(&table.lock);
  const u32 n = cy_finals_open(holds_open);
  unlock(&table.lock);
  return n;
}
void cys_tcp_shutdown(i64 h) {
  SK(shutdown)(sock_use(h), SHUT_WR);
  slot_done(h, SOCK_SLOT);
}
/* "host\tport" of an address */
static CyS address_text(const struct sockaddr_storage* a, socklen_t size) {
  char host[128] = "", port[16] = "0", text[160];
  SK(getnameinfo)((const struct sockaddr*)a, size, host, sizeof host, port, sizeof port, NI_NUMERICHOST | NI_NUMERICSERV);
  snprintf(text, sizeof text, "%s\t%s", host, port);
  return cy_str_z(text);
}
CYS_TEXT_FN(cys_sock_address, (i64 h, bool peer), (h, peer)) {
  Sock s = sock_use(h);
  struct sockaddr_storage a = { 0 };
  socklen_t size = sizeof a;
  u32 e = (peer ? SK(getpeername)(s, (struct sockaddr*)&a, &size) : SK(getsockname)(s, (struct sockaddr*)&a, &size)) ? sock_error() : 0;
  bool closed = slot_done(h, SOCK_SLOT);
  if (e) fail_sock(closed, e);
  return address_text(&a, size);
}
/* The first address of a computer as text */
CYS_TEXT_FN(cys_resolve, (CyS host, bool v6), (host, v6)) {
  net_init();
  AddrInfo* list = resolve(host, 0, v6 ? AF_INET6 : AF_INET, false);
  struct sockaddr_storage a = { 0 };
  socklen_t size = list ? (socklen_t)list->ai_addrlen : 0;
  if (list) memcpy(&a, list->ai_addr, (size_t)size);
  resolve_free(list);
  const CyS t = address_text(&a, size);
  return cy_str_slice(t, 0, cy_str_find(t, CY_S_LIT("\t"), 0), 1, 2, NULL);
}
/* UDP. The socket is made without an address; cys_udp_bind() gives it one. */
i64 cys_udp_open(bool v6) {
  net_init();
  Sock s = SK(socket)(v6 ? AF_INET6 : AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if (s == NO_SOCK && SOCK_NONE_LEFT(sock_error())) { cy_gc_collect(); s = SK(socket)(v6 ? AF_INET6 : AF_INET, SOCK_DGRAM, IPPROTO_UDP); }
  if (s == NO_SOCK) fail_os(sock_error(), NULL);
#ifdef _WIN32
  SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0);
  /* otherwise a packet to a closed port makes a later recvfrom fail */
  BOOL off = FALSE;
  DWORD got;
  SK(WSAIoctl)(s, _WSAIOW(IOC_VENDOR, 12), &off, sizeof off, NULL, 0, &got, NULL, NULL);
#endif
  return handle_new(SOCK_SLOT, NULL, s);
}
static void udp_address(i64 h, CyS host, i64 port, bool listen, struct sockaddr_storage* a, socklen_t* size) {
  struct sockaddr_storage own = { 0 };
  Sock s = sock_use(h);
  int type = AF_INET;
#ifdef _WIN32
  WSAPROTOCOL_INFOW info;
  int n = sizeof info;
  if (!SK(getsockopt)(s, SOL_SOCKET, SO_PROTOCOL_INFOW, (char*)&info, &n)) type = info.iAddressFamily;
#else
  socklen_t n = sizeof own;
  if (!getsockname(s, (struct sockaddr*)&own, &n)) type = own.ss_family;
#endif
  slot_done(h, SOCK_SLOT);
  (void)own;
  AddrInfo* list = resolve(host, port, type, listen);
  *size = list ? (socklen_t)list->ai_addrlen : 0;
  if (list) memcpy(a, list->ai_addr, (size_t)*size);
  resolve_free(list);
}
void cys_udp_bind(i64 h, CyS host, i64 port) {
  struct sockaddr_storage a = { 0 };
  socklen_t size;
  udp_address(h, host, port, true, &a, &size);
  u32 e = SK(bind)(sock_use(h), (struct sockaddr*)&a, size) ? sock_error() : 0;
  slot_done(h, SOCK_SLOT);
  char buf[256];
  if (e) fail_net(failure(e, buf), host, port);
}
void cys_udp_send(i64 h, CyListU8* data, CyS host, i64 port) {
  struct sockaddr_storage a = { 0 };
  socklen_t size;
  udp_address(h, host, port, false, &a, &size);
  i64 k = SK(sendto)(sock_use(h), (const char*)data->data, (int)CY_LEN(data), 0, (struct sockaddr*)&a, size);
  u32 e = k < 0 ? sock_error() : 0;
  bool closed = slot_done(h, SOCK_SLOT);
  if (e) fail_sock(closed, e);
  KEEP(data);
}
_Static_assert(sizeof(struct sockaddr_storage) <= sizeof cy_th.sender, "room for the sender of a packet");
/* One packet, of which at most max bytes are kept; cys_udp_sender() tells where it came from. */
CyListU8* cys_udp_recv(i64 h, i64 max) {
  char* buf = malloc((size_t)MAX(MIN(max, 65536), 1));
  if (!buf) fail_memory();
  Sock s = sock_use(h);
  u32 e = 0;
  i64 n = -1;
again:;
  const int go = fiber_ready(s, false);
  if (!go) e = SOCK_TIMEOUT;
  else {
    socklen_t size = sizeof cy_th.sender;
    sock_enter(s);
    n = go == STOP ? -1 : SK(recvfrom)(s, buf, (int)MIN(max, 65536), 0, (struct sockaddr*)cy_th.sender, &size);
    cy_th.sender_n = (u32)size;
    e = n < 0 ? sock_error() : 0;
    sock_leave();
    if (n < 0 && SIGNALLED()) {
      slot_done(h, SOCK_SLOT);
      free(buf);
      cy_signal_answer();
      return cys_udp_recv(h, max);
    }
#ifndef _WIN32
    if (n < 0 && e == EINTR) goto again;
#endif
    if (go == STOP) goto again;
#ifdef _WIN32
    if (e == WSAEMSGSIZE) { n = MIN(max, 65536); e = 0; } /* the rest of a longer packet is lost, as elsewhere */
#endif
  }
  bool closed = slot_done(h, SOCK_SLOT);
  if (n < 0) { free(buf); fail_sock(closed, e); }
  CyListU8* l = list_u8_new(buf, n);
  free(buf);
  return l;
}
CYS_TEXT_FN(cys_udp_sender, (void), ()) { return address_text((const struct sockaddr_storage*)(const void*)cy_th.sender, (socklen_t)cy_th.sender_n); }
/* option: 1 SO_BROADCAST, 2 TCP_NODELAY, 3 SO_KEEPALIVE */
void cys_sock_option(i64 h, i64 option, i64 value) {
  Sock s = sock_use(h);
  if (option == 1) sock_flag(s, SOL_SOCKET, SO_BROADCAST, (int)value);
  else if (option == 2) sock_flag(s, IPPROTO_TCP, TCP_NODELAY, (int)value);
  else if (option == 3) sock_flag(s, SOL_SOCKET, SO_KEEPALIVE, (int)value);
  slot_done(h, SOCK_SLOT);
}
i64 cys_tcp_port(i64 h) {
  Sock s = sock_use(h);
  struct sockaddr_storage a;
  socklen_t size = sizeof a;
  u32 e = SK(getsockname)(s, (struct sockaddr*)&a, &size) ? sock_error() : 0;
  bool closed = slot_done(h, SOCK_SLOT);
  if (e) fail_sock(closed, e);
  u16 port;
  if (a.ss_family == AF_INET6) { struct sockaddr_in6 v6; memcpy(&v6, &a, sizeof v6); port = v6.sin6_port; }
  else { struct sockaddr_in v4; memcpy(&v4, &a, sizeof v4); port = v4.sin_port; }
  return __builtin_bswap16(port);
}
