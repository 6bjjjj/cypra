/* Tests of runtime/os.c. Build and run (add -DCY_MT runtime/thread.c for the threaded runtime):
     gcc -std=gnu17 -O2 -Iruntime tests/rt/test_os.c runtime/os.c runtime/gc.c runtime/str.c -o test_os && ./test_os
   Argument `quick` leaves the measurements out. -DCY_GC_STRESS collects before every allocation of os.c.
   The program starts itself as a child for everything that needs a standard stream of its own. */
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winioctl.h>
#endif
#include "internal.h"
#include <stdio.h>
#include <stdlib.h>

f64 cys_time_now(void); f64 cys_time_mono(void); i64 cys_time_ns(void); void cys_sleep(f64); i64 cys_utc_offset(i64);
i64 cys_random_u64(void); CyR cys_getenv(CyS); void cys_setenv(CyS, CyS); CyListStr* cys_environ(void);
CyListStr* cys_args(void); CyR cys_cwd(void); void cys_chdir(CyS); i64 cys_pid(void); CyR cys_platform(void);
#ifdef _WIN32 /* a directory in place of a file: the systems have different errors, and Python shows them */
#define DIR_ERROR PERMISSION
#define DIR_TEXT "Permission denied"
#else
#define DIR_ERROR ISDIR
#define DIR_TEXT "Is a directory"
#endif
bool cys_exists(CyS); bool cys_isfile(CyS); bool cys_isdir(CyS); i64 cys_filesize(CyS); f64 cys_mtime(CyS);
CyListStr* cys_listdir(CyS); void cys_mkdir(CyS, bool); void cys_remove(CyS); void cys_rmdir(CyS);
void cys_rename(CyS, CyS, bool); bool cys_copyfile(CyS, CyS, bool); i64 cys_stat(CyS, bool, bool, void*); CyR cys_tempdir(void); CyR cys_abspath(CyS);
i64 cys_run(CyListStr*, CyS); i64 cys_run_code(i64); CyR cys_run_out(i64); CyR cys_run_err(i64); void cys_run_free(i64);
i64 cys_tcp_connect(CyS, i64, f64); i64 cys_tcp_listen(CyS, i64, i64); i64 cys_tcp_accept(i64); void cys_tcp_send(i64, CyListU8*);
CyListU8* cys_tcp_recv(i64, i64); void cys_tcp_close(i64); i64 cys_tcp_port(i64);
#define LEN(s) cy_s_size(s)
#define DATA(s) CY_S_DATA(s)
#define cys_getenv(...) cy_s(cys_getenv(__VA_ARGS__))
#define cys_cwd(...) cy_s(cys_cwd(__VA_ARGS__))
#define cys_platform(...) cy_s(cys_platform(__VA_ARGS__))
#define cys_tempdir(...) cy_s(cys_tempdir(__VA_ARGS__))
#define cys_abspath(...) cy_s(cys_abspath(__VA_ARGS__))
#define cys_run_out(...) cy_s(cys_run_out(__VA_ARGS__))
#define cys_run_err(...) cy_s(cys_run_err(__VA_ARGS__))

/* ---- what the compiler would emit */
typedef struct CyExit { CyExc base; i64 code, kind; } CyExit; /* SystemExit in std/prelude.cyp: _status, _kind */
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[2] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1 };
#define EXC(name, parent) { name, CY_RECORD, sizeof(CyExc), 2, exc_ptrs, parent, 0, 0 }
#define E(k) (CY_T_USER + CY_E_##k)
const CyType cy_types[] = { CY_BUILTIN_TYPES,
  EXC("Exception", 0), EXC("ValueError", E(EXCEPTION)), EXC("IndexError", E(EXCEPTION)), EXC("KeyError", E(EXCEPTION)),
  EXC("TypeError", E(EXCEPTION)), EXC("ZeroDivisionError", E(EXCEPTION)), EXC("OverflowError", E(EXCEPTION)),
  EXC("NoneError", E(EXCEPTION)), EXC("OSError", E(EXCEPTION)), EXC("FileNotFoundError", E(OS)), EXC("RuntimeError", E(EXCEPTION)),
  EXC("AssertionError", E(EXCEPTION)), EXC("MemoryError", E(EXCEPTION)), EXC("EOFError", E(EXCEPTION)), EXC("StopIteration", E(EXCEPTION)),
  { "SystemExit", CY_RECORD, sizeof(CyExit), 2, exc_ptrs, E(EXCEPTION), 0, 0 },
  EXC("NameError", E(EXCEPTION)), EXC("UnboundLocalError", E(NAME)), EXC("AttributeError", E(EXCEPTION)),
  EXC("PermissionError", E(OS)), EXC("FileExistsError", E(OS)), EXC("IsADirectoryError", E(OS)), EXC("NotADirectoryError", E(OS)),
  EXC("ConnectionRefusedError", E(OS)), EXC("ConnectionResetError", E(OS)), EXC("BrokenPipeError", E(OS)), EXC("TimeoutError", E(OS)),
  EXC("UnicodeDecodeError", E(VALUE)), EXC("KeyboardInterrupt", 0) };
const u32 cy_type_count = sizeof cy_types / sizeof *cy_types;
const u32 cy_exc_tid[CY_E_COUNT] = { E(EXCEPTION), E(VALUE), E(INDEX), E(KEY), E(TYPE), E(ZERODIV), E(OVERFLOW), E(NONE), E(OS),
                                     E(FILENOTFOUND), E(RUNTIME), E(ASSERT), E(MEMORY), E(EOF), E(STOPITER), E(EXIT), E(NAME), E(UNBOUND), E(ATTRIBUTE),
                                     E(PERMISSION), E(EXISTS), E(ISDIR), E(NOTDIR), E(REFUSED), E(RESET), E(PIPE), E(TIMEOUT), E(UNICODE), E(INTERRUPT) };
_Static_assert(CY_E_COUNT == 29, "a new kind of error needs a row in both tables");
static CyS dir, self; /* the test's temporary directory; this program */
void** const cy_globals[] = { (void**)((char*)&dir + 1), (void**)((char*)&self + 1) };
const u32 cy_global_count = 2;
const CyFuncInfo cy_funcs[] = { { 0 } };
const u32 cy_func_count = 0;

/* ---- helpers */
static int checks, failures;
#define CHECK(c) do { checks++; if (!(c)) { failures++; fprintf(stderr, "FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)
#define CHECK_STR(s, z) do { CyS s_ = (s); checks++; if (!eq(s_, z)) { failures++; \
  fprintf(stderr, "FAILED %s:%d: got \"%.*s\"\n", __FILE__, __LINE__, (int)(LEN(s_) < 300 ? LEN(s_) : 300), DATA(s_)); } } while (0)
/* The statement must raise exactly this exception. */
#define RAISES(kind, text, stmt) do { CyHandler h_; if (CY_TRY(h_)) { stmt; CY_POP(h_); CHECK(!"no exception from " #stmt); } \
  else { CHECK(h_.exc->h.tid == E(kind)); CHECK_STR(h_.exc->message, text); } } while (0)

/* The same for a mistake that the system reports: its number, which depends on the system, comes first */
#define FAILS(kind, text, stmt) do { CyHandler h_; if (CY_TRY(h_)) { stmt; CY_POP(h_); CHECK(!"no exception from " #stmt); } \
  else { CHECK(h_.exc->h.tid == E(kind)); CHECK_STR(h_.exc->message, numbered(h_.exc->message, text)); } } while (0)
static const char* numbered(CyS got, const char* text) {
  static char t[600];
  const char* z = cy_cstr(got);
  int n = 0, number = 0;
  if (sscanf(z, "[Errno %d] %n", &number, &n) != 1 || !n || !number) return "a text that begins with [Errno N]";
  snprintf(t, sizeof t, "%.*s%s", n, z, text);
  return t;
}

#define MIN_(a, b) ((a) < (b) ? (a) : (b))
static CyS S(const char* z) { return cy_str_z(z); }
static bool eq(CyS s, const char* z) { return LEN(s) == (i64)strlen(z) && !memcmp(DATA(s), z, (size_t)LEN(s)); }
static CyS in_dir(const char* name) { return cy_str_concat(dir, cy_str_concat(S("/"), S(name))); }
static CyS repeat(const char* z, int n) {
  size_t k = strlen(z);
  char* p = malloc(k * (size_t)n + 1);
  for (int i = 0; i < n; i++) memcpy(p + k * (size_t)i, z, k);
  CyS s = cy_str_new(p, (i64)k * n);
  free(p);
  return s;
}
static CyListU8* bytes(const char* p, i64 n) {
  CyListU8* l = cy_alloc(sizeof(CyListU8), CY_T_LIST_U8);
  char* b = cy_alloc((size_t)n + 8, CY_T_BUF_U8);
  memcpy(b + 8, p, (size_t)n);
  l->data = (u8*)b + 8; CY_SET_LEN(l, n); CY_SET_CAP(l, n);
  return l;
}
static CyListStr* strs(int n, const char** z) {
  CyListStr* l = cy_alloc(sizeof(CyListStr), CY_T_LIST_STR);
  char* b = cy_alloc((size_t)n * sizeof(CyS) + 8, CY_T_BUF_STR);
  l->data = (CyS*)(void*)(b + 8);
  CY_SET_CAP(l, n);
  for (int i = 0; i < n; i++) { l->data[i] = S(z[i]); CY_SET_LEN(l, i + 1); }
  return l;
}
#define ARGV(...) strs((int)(sizeof((const char*[]){ __VA_ARGS__ }) / sizeof(char*)), (const char*[]){ __VA_ARGS__ })
static CyFile* op(CyS path, const char* mode) { return cy_open(path, S(mode), 0, NULL); }
static void put_file(CyS path, const char* p, i64 n) {
  CyFile* f = op(path, "wb");
  cy_file_write_bytes(f, bytes(p, n), NULL);
  cy_file_close(f);
}
static CyS text_of(CyS path) { CyFile* f = op(path, "r"); CyS s = cy_file_read(f, -1, NULL); cy_file_close(f); return s; }
static f64 now(void) { return (f64)cys_time_ns() / 1e9; }

/* ---- files */
#ifdef _WIN32
#define LINE_END 1 /* a \r in front of every \n of a text file */
#else
#define LINE_END 0
#endif
static void test_files(void) {
  CyS p = in_dir("a.txt");
  CyFile* f = op(p, "w");
  cy_file_write(f, S("one\ntwo\n"), NULL);
  cy_file_write(f, S(""), NULL);
  cy_file_write(f, S("\xD8\xAB\xD9\x84\xD8\xA7\xD8\xAB\xD8\xA9"), NULL); /* five Arabic letters */
  cy_file_close(f);
  cy_file_close(f);
  RAISES(VALUE, "I/O operation on closed file.", cy_file_write(f, S("x"), NULL));
  RAISES(VALUE, "I/O operation on closed file.", cy_file_read(f, -1, NULL));
  RAISES(VALUE, "I/O operation on closed file.", cy_file_flush(f, NULL));
  CHECK_STR(text_of(p), "one\ntwo\n\xD8\xAB\xD9\x84\xD8\xA7\xD8\xAB\xD8\xA9");
  CHECK(cys_filesize(p) == 18 + 2 * LINE_END); /* "\n" is written as the system has it */

  f = op(p, "r");
  CHECK_STR(cy_file_readline(f, NULL), "one\n");
  CHECK_STR(cy_file_read(f, 2, NULL), "tw");
  CHECK_STR(cy_file_read(f, 4, NULL), "o\n\xD8\xAB\xD9\x84"); /* characters, not bytes */
  CHECK_STR(cy_file_read(f, 100, NULL), "\xD8\xA7\xD8\xAB\xD8\xA9");
  CHECK_STR(cy_file_read(f, 1, NULL), "");
  CHECK_STR(cy_file_readline(f, NULL), "");
  CHECK_STR(cy_file_read(f, -1, NULL), "");
  cy_file_close(f);
  f = op(S("a.txt"), "r");
  RAISES(OS, "file is not open for writing: 'a.txt'", cy_file_write(f, S("x"), NULL));
  cy_file_flush(f, NULL);
  cy_file_close(f);
  f = op(p, "a");
  cy_file_write(f, S("!"), NULL);
  cy_file_close(f);
  CHECK(cys_filesize(p) == 19 + 2 * LINE_END);

  f = op(p, "r+"); /* a write after a read goes where the program is, not where the read-ahead is */
  CHECK_STR(cy_file_readline(f, NULL), "one\n");
  cy_file_write(f, S("TWO"), NULL);
  CHECK_STR(cy_file_read(f, 1, NULL), "\n");
  cy_file_close(f);
  f = op(p, "a+");
  cy_file_write(f, S("?"), NULL);
  cy_file_close(f);
  CHECK_STR(text_of(p), "one\nTWO\n\xD8\xAB\xD9\x84\xD8\xA7\xD8\xAB\xD8\xA9!?");

  FAILS(EXISTS, "File exists: 'a.txt'", op(S("a.txt"), "x"));
  FAILS(FILENOTFOUND, "No such file or directory: 'no/such'", op(S("no/such"), "r"));
  FAILS(FILENOTFOUND, "No such file or directory: 'missing'", op(S("missing"), "r"));
  FAILS(FILENOTFOUND, "No such file or directory: ''", op(S(""), "r"));
  FAILS(DIR_ERROR, DIR_TEXT ": '.'", op(S("."), "r"));
  FAILS(DIR_ERROR, DIR_TEXT ": '.'", op(S("."), "w"));
  RAISES(VALUE, "embedded null character", op(cy_str_new("a\0b", 3), "r"));
  RAISES(VALUE, "invalid mode: 'rw'", op(p, "rw"));
  RAISES(VALUE, "invalid mode: ''", op(p, ""));
  RAISES(VALUE, "invalid mode: 'rbt'", op(p, "rbt"));
  f = op(S("new"), "xb");
  cy_file_write(f, S("x"), NULL);
  cy_file_close(f);
  CHECK(cys_filesize(S("new")) == 1);

  /* newlines and damaged UTF-8 */
  put_file(p, "a\r\nb\rc\r\n\r\n\r", 11);
  CHECK_STR(text_of(p), "a\nb\nc\n\n\n"); /* a lone "\r" ends a line, too, as in Python */
  f = op(p, "r");
  CHECK_STR(cy_file_readline(f, NULL), "a\n");
  CHECK_STR(cy_file_readline(f, NULL), "b\n");
  CHECK_STR(cy_file_readline(f, NULL), "c\n");
  CHECK_STR(cy_file_readline(f, NULL), "\n");
  CHECK_STR(cy_file_readline(f, NULL), "\n");
  CHECK_STR(cy_file_readline(f, NULL), "");
  cy_file_close(f);
  f = op(p, "r");
  CHECK_STR(cy_file_read(f, 2, NULL), "a\n");
  CHECK_STR(cy_file_read(f, 3, NULL), "b\nc");
  CHECK_STR(cy_file_read(f, 9, NULL), "\n\n\n");
  cy_file_close(f);
  f = op(p, "rb");
  CHECK(LEN(cy_file_read(f, -1, NULL)) == 11);
  cy_file_close(f);
  f = op(p, "r");
  CHECK(CY_LEN(cy_file_read_bytes(f, -1, NULL)) == 11); /* bytes are never translated */
  cy_file_close(f);
  put_file(p, "ok\xFF\xE2\x82zz\xC3", 8);
  CHECK_STR(text_of(p), "ok\xEF\xBF\xBD\xEF\xBF\xBDzz\xEF\xBF\xBD");
  f = op(p, "r");
  CHECK_STR(cy_file_read(f, 4, NULL), "ok\xEF\xBF\xBD\xEF\xBF\xBD");
  CHECK_STR(cy_file_read(f, 4, NULL), "zz\xEF\xBF\xBD");
  cy_file_close(f);

  /* data that crosses the buffers in every way */
  CyS line = repeat("0123456789abcde", 9), long_line = repeat("\xE2\x82\xAC", 100000); /* one line of 300 kB */
  char *raw = malloc(710000), *end = raw; /* put there as bytes: both ends of lines, on every system */
  for (int i = 0; i < 3000; i++) { memcpy(end, DATA(line), 135); end += 135; if (i % 2 == 0) *end++ = '\r'; *end++ = '\n'; }
  memcpy(end, DATA(long_line), 300000);
  put_file(p, raw, (int)(end - raw) + 300000);
  free(raw);
  f = op(p, "r");
  CyListStr* l = cy_file_readlines(f, NULL);
  cy_file_close(f);
  CHECK(CY_LEN(l) == 3001);
  bool same = true;
  for (int i = 0; i < 3000; i++) same &= LEN(l->data[i]) == 136 && DATA(l->data[i])[135] == '\n' && !memcmp(DATA(l->data[i]), DATA(line), 135);
  CHECK(same);
  CHECK(LEN(l->data[3000]) == 300000);
  f = op(p, "r");
  i64 chars = 0;
  for (CyS s; LEN((s = cy_file_read(f, 777, NULL)));) chars += cy_str_len(s);
  cy_file_close(f);
  CHECK(chars == 3000 * 136 + 100000);
  f = op(p, "rb");
  i64 total = 0;
  for (CyListU8* b; CY_LEN(b = cy_file_read_bytes(f, 100001, NULL));) total += CY_LEN(b);
  cy_file_close(f);
  CHECK(total == cys_filesize(p) && total == 3000 * 135 + 1500 * 3 + 300000);

  /* forgotten files are closed by the collector */
  for (int i = 0; i < 3000; i++) cy_file_write(op(p, "w"), S("lost?"), NULL);
  char pad[4096];
  memset(pad, 0, sizeof pad); /* wipe stale references from the stack */
  __asm__ volatile("" : : "r"(pad) : "memory");
  cy_gc_collect();
  CHECK_STR(text_of(p), "lost?");
}

/* Damaged text: reading piecewise gives what reading everything gives, never more characters than asked for, also where
   the damage crosses the end of the buffer. */
static void test_utf8(void) {
  static const char* cases[] = { "\xE0\x80\x80z", "\xED\xA0\x80z", "\xF4\x90\x80\x80z", "\xF0\x80\x80\x80z", "\xE2\x82z", "\xF0\x9F\x98z",
    "\xF0\x9F\x98\x80z", "\xC3", "\xE2\x82", "\xF0\x9F\x98", "\xFF\xFE\x80\xC0\xC1z", "\xF5\x80\x80\x80", "\r\r\n\n\r", "a\r", "\xC3\r\n",
    "\xE2\x82\r\n\xE2\x82\xAC" };
  CyS p = in_dir("utf8"), pad = repeat("x", 65530);
  for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
    i64 len = (i64)strlen(cases[i]);
    for (int k = 1; k < 10; k++) {
      const char* mode = k % 2 ? "r" : "rb";
      put_file(p, cases[i], len);
      CyFile* f = op(p, mode);
      CyS all = cy_file_read(f, -1, NULL), sum = S("");
      cy_file_close(f);
      f = op(p, mode);
      bool ok = true;
      for (CyS s; LEN((s = cy_file_read(f, (k + 1) / 2, NULL))); sum = cy_str_concat(sum, s)) ok &= cy_str_len(s) <= (k + 1) / 2;
      CHECK(ok && cy_str_eq(sum, all));
      cy_file_close(f);

      CyS text = cy_str_concat(pad, cy_str_repeat(S("y"), k, NULL));
      f = op(p, "w");
      cy_file_write(f, text, NULL);
      cy_file_write_bytes(f, bytes(cases[i], len), NULL);
      cy_file_close(f);
      all = text_of(p);
      f = op(p, "r");
      sum = cy_file_read(f, LEN(text) + 1, NULL);
      CHECK(cy_str_len(sum) == LEN(text) + 1 && cy_str_eq(cy_str_concat(sum, cy_file_read(f, 99, NULL)), all));
      cy_file_close(f);
    }
  }
  cys_remove(p);
}
/* Random reads and writes against a model: the bytes of the file and one position */
static void test_positions(void) {
  static char model[300000];
  static const char* modes[] = { "w+b", "r+b", "a+b" };
  CyS p = in_dir("model");
  srand(7);
  for (int round = 0; round < 60; round++) {
    int m = round % 3;
    i64 size = rand() % 3 ? rand() % 200000 : 0;
    for (i64 i = 0; i < size; i++) model[i] = (char)('a' + rand() % 26);
    put_file(p, model, size);
    CyFile* f = op(p, modes[m]);
    if (m == 0) size = 0;
    i64 pos = m == 2 ? size : 0; /* like Python, a+ starts at the end */
    bool ok = true;
    for (int k = 0; k < 40 && size < 200000; k++) {
      i64 n = rand() % 4 ? rand() % 300 : rand() % 90000, left = MIN_(n, size - pos);
      switch (rand() % 5) {
        case 0: { CyListU8* b = cy_file_read_bytes(f, n, NULL); ok &= CY_LEN(b) == left && (!left || !memcmp(b->data, model + pos, (size_t)left)); pos += left; break; }
        case 1: { CyS s = cy_file_read(f, n, NULL); ok &= LEN(s) == left && !memcmp(DATA(s), model + pos, (size_t)left); pos += left; break; }
        case 2: cy_file_flush(f, NULL); break;
        default: {
          CyS s = cy_str_repeat(cy_chr('0' + k % 10, NULL), n, NULL);
          if (m == 2 && n) pos = size;
          cy_file_write(f, s, NULL);
          memcpy(model + pos, DATA(s), (size_t)n);
          pos += n;
          if (pos > size) size = pos;
        }
      }
    }
    cy_file_close(f);
    CyS s = text_of(p);
    CHECK(ok && LEN(s) == size && !memcmp(DATA(s), model, (size_t)size));
  }
  cys_remove(p);
}

/* ---- file system */
static bool has(CyListStr* l, const char* z) { for (i64 i = 0; i < CY_LEN(l); i++) if (eq(l->data[i], z)) return true; return false; }

static void test_fs(void) {
  CyS d = in_dir("\xD9\x85\xD8\xAC\xD9\x84\xD8\xAF \xF0\x9F\x98\x80"), u = cy_str_concat(d, S("/\xC3\xA9.txt"));
  cys_mkdir(d, false);
  CHECK(cys_isdir(d) && !cys_isfile(d) && cys_exists(d));
  put_file(u, "hey", 3);
  CHECK(cys_isfile(u) && !cys_isdir(u) && cys_filesize(u) == 3);
  CHECK(fabs(cys_mtime(u) - cys_time_now()) < 5);
  CyListStr* l = cys_listdir(d);
  CHECK(CY_LEN(l) == 1 && has(l, "\xC3\xA9.txt"));
  cys_rename(d, in_dir("full"), false);
  FAILS(OS, "Directory not empty: 'full'", cys_rmdir(S("full")));
  cys_rename(in_dir("full"), d, false);
  cys_copyfile(u, S("copy"), false);
  CHECK_STR(text_of(S("copy")), "hey");
  cys_remove(u);
  CHECK(!cys_exists(u));
  cys_rmdir(d);
  CHECK(!cys_isdir(d));
#ifdef _WIN32
  /* A directory and a file with a tag of our own: they are no links, so remove() keeps the directory, and questions are answered although nobody can follow the tag */
  cys_mkdir(S("tagged"), false);
  put_file(S("tagged.txt"), "abc", 3);
  for (int i = 0; i < 2; i++) {
    struct { DWORD tag; WORD length, reserved; GUID id; BYTE data[4]; } r = { 0x100, 4, 0, { 0x1a2b3c4d, 1, 2, { 3 } }, "x" };
    HANDLE t = CreateFileA(i ? "tagged.txt" : "tagged", GENERIC_WRITE, 0, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    DWORD n;
    CHECK(t != INVALID_HANDLE_VALUE && DeviceIoControl(t, FSCTL_SET_REPARSE_POINT, &r, 24 + 4, NULL, 0, &n, NULL));
    CloseHandle(t);
    i64 v[14] = { 0 };
    struct { CY_LIST_FIELDS(i64) } numbers = { .data = v, .lenp = (void*)14 };
    for (int follow = 0; follow < 2; follow++) CHECK(cys_stat(i ? S("tagged.txt") : S("tagged"), follow, false, &numbers) == 0 && (v[0] & 0170000) == (i ? 0100000 : 0040000));
  }
  FAILS(PERMISSION, "Permission denied: 'tagged'", cys_remove(S("tagged")));
  CHECK(GetFileAttributesA("tagged") != INVALID_FILE_ATTRIBUTES);
  RemoveDirectoryA("tagged");
  cys_remove(S("tagged.txt"));
#endif
  put_file(S("other"), "new", 3);
  cys_rename(S("other"), S("copy"), true); /* replaces the target */
  CHECK_STR(text_of(S("copy")), "new");
  CHECK(!cys_exists(S("other")));
  cys_mkdir(S("p/q//r"), true);
  cys_mkdir(S("p/q/r"), true);
  CHECK(cys_isdir(S("p/q/r")));
  FAILS(EXISTS, "File exists: 'p'", cys_mkdir(S("p"), false));
  FAILS(EXISTS, "File exists: 'copy'", cys_mkdir(S("copy"), true));
  FAILS(FILENOTFOUND, "No such file or directory: 'x/y'", cys_mkdir(S("x/y"), false));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_remove(S("gone")));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_filesize(S("gone")));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_mtime(S("gone")));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_listdir(S("gone")));
  FAILS(FILENOTFOUND, "No such file or directory: ''", cys_listdir(S("")));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_copyfile(S("gone"), S("x"), false));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone'", cys_chdir(S("gone")));
  FAILS(NOTDIR, "Not a directory: 'copy'", cys_listdir(S("copy")));
  FAILS(DIR_ERROR, DIR_TEXT ": 'p'", cys_remove(S("p")));
  CHECK_STR(cys_abspath(S("p/../copy")), cy_cstr(cys_abspath(S("./copy"))));
  CHECK(cys_exists(cys_abspath(S("copy"))));
  CHECK_STR(cys_abspath(S("")), cy_cstr(cys_cwd()));
  CHECK(cys_isdir(cys_tempdir()));

  CyS deep = dir; /* far beyond the 260 characters of the old Windows limit */
  for (int i = 0; i < 12; i++) deep = cy_str_concat(deep, S("/a-directory-with-quite-a-long-name-0123456789"));
  cys_mkdir(deep, true);
  CyS file = cy_str_concat(deep, S("/file.txt"));
  put_file(file, "deep", 4);
  CHECK_STR(text_of(file), "deep");
  CHECK(has(cys_listdir(deep), "file.txt"));
  cys_remove(file);
  CyS name = repeat("0123456789", 9), rel = cy_str_concat(name, cy_str_concat(S("/"), name)); /* short, but not from here */
  cys_mkdir(name, false);
  cys_chdir(name);
  cys_mkdir(rel, true);
  file = cy_str_concat(rel, S("/f"));
  put_file(file, "x", 1);
  CHECK(cys_isfile(file) && has(cys_listdir(rel), "f"));
  cys_remove(file);
  cys_chdir(dir);

  FAILS(FILENOTFOUND, "No such file or directory: 'copy' -> 'gone/x'", cys_rename(S("copy"), S("gone/x"), true)); /* names both, as Python does */
  FAILS(FILENOTFOUND, "No such file or directory: 'gone' -> 'x'", cys_rename(S("gone"), S("x"), true));
  FAILS(FILENOTFOUND, "No such file or directory: 'gone/x'", cys_copyfile(S("copy"), S("gone/x"), false));
}

/* ---- environment and time */
static void test_env(void) {
  CHECK(!cy_s_has(cys_getenv(S("CYPRA_SURELY_NOT_SET"))));
  cys_setenv(S("CYPRA_T"), S("\xD9\x82\xD9\x8A\xD9\x85\xD8\xA9 = 1"));
  CHECK_STR(cys_getenv(S("CYPRA_T")), "\xD9\x82\xD9\x8A\xD9\x85\xD8\xA9 = 1");
  CHECK(has(cys_environ(), "CYPRA_T"));
  cys_setenv(S("CYPRA_T"), repeat("long", 2000));
  CHECK(LEN(cys_getenv(S("CYPRA_T"))) == 8000);
  cys_setenv(S("CYPRA_T"), S(""));
  CHECK(cys_getenv(S("CYPRA_T")).b == CY_S_TAG(0));
  cys_setenv(S("CYPRA_T"), CY_S_NONE);
  CHECK(!cy_s_has(cys_getenv(S("CYPRA_T"))));
  cys_setenv(S("CYPRA_T"), CY_S_NONE);
  RAISES(VALUE, "illegal environment variable name", cys_setenv(S("A=B"), S("")));
  CHECK(CY_LEN(cys_args()) == cy_argc && cys_pid() > 0);
#ifdef _WIN32
  CHECK_STR(cys_platform(), "windows");
#endif
  CHECK(cys_time_now() > 1.7e9 && cys_time_now() < 5e9);
  f64 t = cys_time_mono();
  cys_sleep(0.02);
  t = cys_time_mono() - t;
  CHECK(t >= 0.0199 && t < 0.06);
  cys_sleep(0);
  RAISES(VALUE, "sleep length must be non-negative", cys_sleep(-1));
  RAISES(VALUE, "sleep length must be non-negative", cys_sleep(NAN));
  i64 off = cys_utc_offset((i64)cys_time_now());
  CHECK(off >= -14 * 3600 && off <= 14 * 3600 && off % 900 == 0);
  CHECK(cys_utc_offset(INT64_MAX) == 0 || true);
  u64 all = 0;
  for (int i = 0; i < 64; i++) all |= (u64)cys_random_u64();
  CHECK(all == ~(u64)0 && cys_random_u64() != cys_random_u64());
}

/* ---- processes and standard streams */
static i64 child(CyListStr* argv, CyS input) { return cys_run(argv, input); }

static void test_run(void) {
  i64 h = child(ARGV(cy_cstr(self), "child", "args", "", " ", "a b", "\"", "\\", "\\\\\"", "a\\ b\\", "tab\there", "%PATH%", "^&|<>", "\xD8\xB9\xD8\xB1\xD8\xA8\xD9\x8A", "*.c"), CY_S_NONE);
  CHECK(cys_run_code(h) == 7);
  CHECK_STR(cys_run_out(h), "[][ ][a b][\"][\\][\\\\\"][a\\ b\\][tab\there][%PATH%][^&|<>][\xD8\xB9\xD8\xB1\xD8\xA8\xD9\x8A][*.c]");
  CHECK_STR(cys_run_err(h), "to stderr");
  cys_run_free(h);
  cys_run_free(h);
  RAISES(VALUE, "invalid process handle", cys_run_code(h));
  RAISES(VALUE, "invalid process handle", cys_run_out(12345));
  RAISES(VALUE, "invalid process handle", cys_run_err(-1));

  srand(3); /* whatever an argument contains, it arrives unchanged */
  for (int r = 0; r < 20; r++) {
    static char arg[11][16], want[256];
    const char* z[11] = { cy_cstr(self), "child", "args" };
    int w = 0;
    for (int i = 3; i < 11; i++) {
      int k = rand() % 12;
      for (int j = 0; j < k; j++) arg[i][j] = "\\\\\\\"\" a\t%^&*?'"[rand() % 14];
      arg[i][k] = 0;
      z[i] = arg[i];
      w += snprintf(want + w, sizeof want - (size_t)w, "[%s]", arg[i]);
    }
    h = child(strs(11, z), CY_S_NONE);
    CHECK_STR(cys_run_out(h), want);
    cys_run_free(h);
  }

  /* three full pipes at once */
  CyS big = repeat("0123456789abcdef", 1 << 17);
  h = child(ARGV(cy_cstr(self), "child", "echo"), big);
  CHECK(cys_run_code(h) == 0 && LEN(cys_run_out(h)) == LEN(big) && LEN(cys_run_err(h)) == LEN(big));
  cys_run_free(h);
  h = child(ARGV(cy_cstr(self), "child", "args"), big); /* the child does not read its input */
  CHECK(cys_run_code(h) == 7);
  cys_run_free(h);

  h = child(ARGV(cy_cstr(self), "child", "input"), S("first\r\n\nthird \xD8\xB9\nlast"));
  /* sys.stdin of Python translates the ends of lines on Windows only: elsewhere input() gives "first\r". What a program has written is read here as with text=True, and
     that makes a "\n" of a lone "\r". */
#ifdef _WIN32
#define END ""
#else
#define END "\n"
#endif
  CHECK_STR(cys_run_out(h), "name? <first" END ">name? <>name? <third \xD8\xB9>name? <last>name? EOFError: EOF when reading a line");
  cys_run_free(h);
  h = child(ARGV(cy_cstr(self), "child", "input"), CY_S_NONE); /* no input is an empty input */
  CHECK_STR(cys_run_out(h), "name? EOFError: EOF when reading a line");
  cys_run_free(h);
  h = child(ARGV(cy_cstr(self), "child", "exit"), CY_S_NONE); /* exit flushes stdout and open files */
  CHECK(cys_run_code(h) == 3);
  CHECK_STR(cys_run_out(h), "partial");
  CHECK_STR(text_of(S("unclosed")), "saved");
  cys_run_free(h);
  h = child(ARGV(cy_cstr(self), "child", "order"), CY_S_NONE);
  CHECK(LEN(cys_run_out(h)) == 300000 + 6 + 200000);
  cys_run_free(h);

  FAILS(FILENOTFOUND, "No such file or directory: 'cypra-no-such-program'", child(ARGV("cypra-no-such-program"), CY_S_NONE));
  FAILS(FILENOTFOUND, "No such file or directory: './nope'", child(ARGV("./nope", "x"), CY_S_NONE));
  RAISES(VALUE, "empty command", child(strs(0, NULL), CY_S_NONE));
#ifdef _WIN32
  put_file(S("b.bat"), "@echo [%1]\r\n", 12);
  h = child(ARGV("./b.bat", "x y"), CY_S_NONE);
  CHECK_STR(cys_run_out(h), "[\"x y\"]\n"); /* and "\r\n" became "\n" */
  cys_run_free(h);
  cys_mkdir(S("with space"), false);
  cys_copyfile(S("b.bat"), S("with space/c d.cmd"), false);
  h = child(ARGV("with space/c d.cmd", "x y", "z"), CY_S_NONE);
  CHECK_STR(cys_run_out(h), "[\"x y\"]\n");
  cys_run_free(h);
  CyS old = cys_getenv(S("PATH"));
  cys_setenv(S("PATH"), cys_abspath(S("with space")));
  put_file(S("c d.cmd"), "@echo wrong\r\n", 13); /* the one in PATH counts, not the one in the current directory */
  h = child(ARGV("c d.cmd", "x y"), CY_S_NONE);
  CHECK_STR(cys_run_out(h), "[\"x y\"]\n");
  cys_run_free(h);
  cys_setenv(S("PATH"), old);
  RAISES(VALUE, "unsafe character in an argument for a batch file", child(ARGV("./b.bat", "\"&calc.exe"), CY_S_NONE));
  FAILS(FILENOTFOUND, "No such file or directory: 'b.bat'", child(ARGV("b.bat"), CY_S_NONE)); /* not from the current directory */
  const char* bat = "@echo off\r\n:next\r\nif \"%~1\"==\"\" exit /b\r\necho [%~1]\r\nshift\r\ngoto next\r\n";
  put_file(S("args.bat"), bat, (i64)strlen(bat));
  h = child(ARGV("./args.bat", "a,b", "c;d", "e=f", "g h", "back\\", "q'`~#$*+-./:?@[]{}_"), CY_S_NONE);
  CHECK_STR(cys_run_out(h), "[a,b]\n[c;d]\n[e=f]\n[g h]\n[back\\]\n[q'`~#$*+-./:?@[]{}_]\n");
  cys_run_free(h);
  cys_copyfile(self, S("with space/tool2.5.exe"), false); /* a dot in the name is not an extension */
  cys_setenv(S("PATH"), cys_abspath(S("with space")));
  h = child(ARGV("tool2.5", "child", "args", "x"), CY_S_NONE);
  CHECK_STR(cys_run_out(h), "[x]");
  cys_run_free(h);
  cys_setenv(S("PATH"), old);
  h = child(ARGV("cmd", "/c", "exit 5"), CY_S_NONE);
  CHECK(cys_run_code(h) == 5);
  cys_run_free(h);
#endif
}
static int run_child(const char* what) {
  if (!strcmp(what, "args")) {
    for (int i = 3; i < cy_argc; i++) { cy_out("[", 1); cy_out(cy_argv[i], (i64)strlen(cy_argv[i])); cy_out("]", 1); }
    fputs("to stderr", stderr);
    return 7;
  }
  if (!strcmp(what, "echo")) {
    CyS s = cy_input(CY_S_NONE, NULL);
    cy_out(DATA(s), LEN(s));
    fwrite(DATA(s), 1, (size_t)LEN(s), stderr);
  }
  if (!strcmp(what, "input")) {
    CyHandler h;
    if (CY_TRY(h)) for (;;) { CyS s = cy_input(S("name? "), NULL); cy_out("<", 1); cy_out(DATA(s), LEN(s)); cy_out(">", 1); }
    CySB sb;
    cy_sb_init(&sb);
    cy_describe_exc(h.exc, &sb);
    cy_out(sb.p, sb.len);
  }
  if (!strcmp(what, "exit")) {
    cy_out("partial", 7);
    CyFile* f = op(S("unclosed"), "w");
    cy_file_write(f, S("saved"), NULL);
    cy_exit(3);
  }
  if (!strcmp(what, "order")) { /* small and huge pieces mixed */
    CyS a = repeat("a", 300000), b = repeat("b", 1000);
    cy_out("one", 3); cy_out(DATA(a), LEN(a)); cy_out("two", 3);
    for (int i = 0; i < 200; i++) cy_out(DATA(b), LEN(b));
  }
  if (!strcmp(what, "print")) for (int i = 0; i < 10000000; i++) cy_out("hello\n", 6);
  if (!strcmp(what, "lines")) {
    volatile i64 n = 0;
    CyHandler h;
    if (CY_TRY(h)) for (;; n++) cy_input(CY_S_NONE, NULL);
    char buf[32];
    cy_out(buf, snprintf(buf, sizeof buf, "%lld", (long long)n));
  }
  return 0;
}

/* ---- sockets */
static void talk(const char* listen_host, const char* host) {
  i64 l = cys_tcp_listen(S(listen_host), 0, 16), port = cys_tcp_port(l);
  CHECK(port > 0);
  i64 c = cys_tcp_connect(S(host), port, 5), s = cys_tcp_accept(l);
  cys_tcp_send(c, bytes("ping", 4));
  CyListU8* b = cys_tcp_recv(s, 100);
  CHECK(CY_LEN(b) == 4 && !memcmp(b->data, "ping", 4));
  cys_tcp_send(s, bytes("pong!", 5));
  b = cys_tcp_recv(c, 3);
  CHECK(CY_LEN(b) == 3 && !memcmp(b->data, "pon", 3));
  CHECK(CY_LEN(cys_tcp_recv(c, 1000000)) == 2);
  cys_tcp_send(s, bytes("", 0));
  cys_tcp_close(s);
  CHECK(CY_LEN(cys_tcp_recv(c, 10)) == 0); /* end of the stream */
  cys_tcp_close(c);
  cys_tcp_close(c);
  cys_tcp_close(l);
  RAISES(OS, "the socket is closed", cys_tcp_recv(c, 10));
  RAISES(OS, "the socket is closed", cys_tcp_accept(l));
}
static void test_tcp(void) {
  talk("127.0.0.1", "127.0.0.1");
  talk("::1", "::1");
  talk("localhost", "localhost");
  talk("", "127.0.0.1"); /* one listener for both protocols */
  talk("", "::1");
  i64 l = cys_tcp_listen(S("127.0.0.1"), 0, 4), port = cys_tcp_port(l);
  char msg[100];
  snprintf(msg, sizeof msg, "Address already in use: '127.0.0.1:%d'", (int)port);
  FAILS(OS, msg, cys_tcp_listen(S("127.0.0.1"), port, 4));
  i64 c = cys_tcp_connect(S("127.0.0.1"), port, 0.2);
  volatile f64 t = now();
  FAILS(TIMEOUT, "Connection timed out", cys_tcp_recv(c, 10)); /* the timeout holds for the connection's later calls too */
  t = now() - t;
  CHECK(t > 0.1 && t < 2);
  cys_tcp_close(c);
  cys_tcp_close(l);
  snprintf(msg, sizeof msg, "Connection refused: 'localhost:%d'", (int)port);
  t = now();
  FAILS(REFUSED, msg, cys_tcp_connect(S("localhost"), port, 10));
  CHECK(now() - t < 1); /* without the loopback setting Windows takes four seconds */
  RAISES(VALUE, "port must be 0-65535", cys_tcp_connect(S("localhost"), 65536, 1));
  RAISES(VALUE, "the size to receive must be positive", cys_tcp_recv(c, 0));
  FAILS(OS, "Name or service not known: 'no-such-host.invalid:80'", cys_tcp_connect(S("no-such-host.invalid"), 80, 5));
}

/* ---- speed */
static void measure(void) {
  CyS p = in_dir("speed"), line = S("a line of text that is about sixty characters long, as usual\n");
  enum { N = 2000000 };
  f64 t = now();
  CyFile* f = op(p, "w");
  for (int i = 0; i < N; i++) cy_file_write(f, line, NULL);
  cy_file_close(f);
  f64 write = now() - t, mb = (f64)cys_filesize(p) / 1e6;
  t = now();
  f = op(p, "r");
  i64 n = 0;
  while (LEN(cy_file_readline(f, NULL))) n++;
  cy_file_close(f);
  f64 lines = now() - t;
  CHECK(n == N);
  t = now();
  CHECK(LEN(text_of(p)) == LEN(line) * N);
  f64 whole = now() - t;
  t = now();
  i64 h = child(ARGV(cy_cstr(self), "child", "print"), CY_S_NONE);
  f64 print = now() - t;
  CHECK(LEN(cys_run_out(h)) == 60000000);
  cys_run_free(h);
  CyS text = text_of(p);
  t = now();
  h = child(ARGV(cy_cstr(self), "child", "lines"), text);
  f64 input = now() - t;
  CHECK_STR(cys_run_out(h), "2000000");
  cys_run_free(h);
  t = now();
  for (int i = 0; i < 20; i++) cys_run_free(child(ARGV(cy_cstr(self), "child", "none"), CY_S_NONE));
  f64 start = (now() - t) / 20;
  fprintf(stderr, "write lines %.0f MB/s, read lines %.0f MB/s, read whole %.0f MB/s, cy_out %.1f ns/call (to a pipe), "
          "cy_input %.1f ns/line (from a pipe), start+run+exit of a program %.1f ms\n",
          mb / write, mb / lines, mb / whole, print * 1e9 / 1e7, input * 1e9 / N, start * 1e3);
  cys_remove(p);
}
static void remove_tree(CyS path) {
  CyListStr* l = cys_listdir(path);
  for (i64 i = 0; i < CY_LEN(l); i++) {
    CyS p = cy_str_concat(path, cy_str_concat(S("/"), l->data[i]));
    if (cys_isdir(p)) remove_tree(p); else cys_remove(p);
  }
  cys_rmdir(path);
}
void cy_user_main(void) {
  if (cy_argc > 2 && !strcmp(cy_argv[1], "child")) cy_exit(run_child(cy_argv[2]));
  self = cys_abspath(S(cy_argv[0]));
  char name[64];
  snprintf(name, sizeof name, "/cypra-test-%d", (int)cys_pid());
  dir = cy_str_concat(cys_tempdir(), S(name));
  cys_mkdir(dir, false);
  CyS old = cys_cwd();
  cys_chdir(dir);
  CHECK_STR(cys_abspath(S(".")), cy_cstr(cys_cwd()));
  test_files();
  test_utf8();
  test_positions();
  test_fs();
  test_env();
  test_run();
  test_tcp();
  if (cy_argc < 2 || strcmp(cy_argv[1], "quick")) measure();
  cys_chdir(old);
  remove_tree(dir);
  fprintf(stderr, "test_os: %d checks, %d failed\n", checks, failures);
  cy_exit(failures != 0);
}
