/* Tests of runtime/str.c.
   Alone:           gcc -std=gnu17 -O2 -DSTR_STUB [-DCY_NO_SIMD] tests/rt/test_str.c runtime/str.c -o test_str
   Real runtime:    gcc -std=gnu17 -O2 [-DCY_MT] tests/rt/test_str.c runtime/{str,gc,os,thread}.c -o test_str   (+ -lpthread -lm on Linux)
   Collector:       the same with -DCY_GC_STRESS: str.c then collects before each of its allocations (use small counts)
   test_str                 the assertions, then random cases checked by Python 3.12
   test_str fuzz N SEED     N random searches and N random steps on a pool of live strings, checked against simple C code
   test_str cross N SEED    N random cases checked by Python
   test_str unicode         every code point checked by Python
   test_str f32             shortest float32 output, 40 million values against their neighbours
   test_str bench           timings */
#ifdef _WIN32
#define PYTHON "python"
#else
#define PYTHON "python3"
#endif
#include "../../runtime/internal.h"
#include <float.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define popen _popen
#define pclose _pclose
#else
#include <sys/mman.h>
#endif

/* ------------------------------------------------------------------ the rest of the runtime */

static const char* const exc_names[CY_E_COUNT] = { "Exception", "ValueError", "IndexError", "KeyError", "TypeError", "ZeroDivisionError",
  "OverflowError", "NoneError", "OSError", "FileNotFoundError", "RuntimeError", "AssertionError", "MemoryError", "EOFError", "StopIteration",
  "SystemExit", "NameError", "UnboundLocalError", "AttributeError", "PermissionError", "FileExistsError", "IsADirectoryError", "NotADirectoryError",
  "ConnectionRefusedError", "ConnectionResetError", "BrokenPipeError", "TimeoutError", "UnicodeDecodeError", "KeyboardInterrupt" };
static char err[4096]; /* "ValueError: message" of the exception TRY caught last */

#ifdef STR_STUB
/* A bump allocator that is rewound between tests. The size is stored before every object, and a fence behind it that is checked. */
static char* arena;
static size_t arena_at, arena_cap = (size_t)1 << 30;
#ifdef cy_th
__attribute__((section(".tls$CY"))) CyThread cy_th_tls = { 0 };
#elif defined(CY_MT)
__thread CyThread cy_th;
#else
CyThread cy_th;
#endif
u64 cy_text_epoch = 1;
bool cy_text_noted;
void* cy_table_room(size_t n) { return calloc(1, n); }
const void* cy_table_ready(const void** place, void* mine, size_t n) { (void)n; return *place = mine; }
static void* catcher[5]; /* not longjmp() of the C library: on Windows that unwinds the stack and wants tables for every function on it */
static const char fence[16] = "\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5\xA5";
static void arena_reset(void) {
  for (size_t at = 0, n; at < arena_at; at += n + 32) {
    memcpy(&n, arena + at + 8, 8);
    if (memcmp(arena + at + 16 + n, fence, 16)) { fprintf(stderr, "bytes after an object of %zu bytes were overwritten\n", n); exit(3); }
  }
  memset(arena, 0, arena_at);
  arena_at = 0;
  cy_text_epoch++;
}
void* cy_alloc_slow(size_t size, u32 tid) {
  size_t n = (size + 15) & ~(size_t)15;
  if (size <= CY_SMALL_MAX) n = cy_class_size(cy_size_class(size));
  if (n > arena_cap - arena_at - 32) { fprintf(stderr, "arena exhausted\n"); exit(3); }
  char* p = arena + arena_at;
  arena_at += n + 32;
  memcpy(p + 8, &n, 8);
  memcpy(p + 16 + n, fence, 16);
  ((CyObj*)(void*)(p + 16))->tid = tid;
  return p + 16;
}
size_t cy_usable_size(const void* obj) { size_t n; memcpy(&n, (const char*)obj - 8, 8); return n; }
size_t cy_slot_size(const void* p) { /* walks the arena: slow, but this is a test */
  if ((uintptr_t)p - (uintptr_t)arena >= arena_at) return 0;
  for (size_t at = 0, n; at < arena_at; at += n + 32) {
    memcpy(&n, arena + at + 8, 8);
    if ((const char*)p < arena + at + 16 + n) return n;
  }
  return 0;
}
void* cy_grow(void* old, size_t keep, size_t size) {
  void* p = cy_alloc_slow(size, ((CyObj*)old)->tid);
  return memcpy(p, old, keep);
}
void* cy_grow_text(void* old, size_t keep, size_t need, size_t size, bool own) { return memcpy(cy_alloc_slow(size, CY_T_BYTES), old, keep); }
void cy_raise(CyExcKind kind, const CyLoc* loc, const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int n = snprintf(err, sizeof err, "%s: ", exc_names[kind]);
  vsnprintf(err + n, sizeof err - (size_t)n, fmt, ap);
  __builtin_longjmp(catcher, 1);
}
void cy_fail_index(i64 i, i64 len, const CyLoc* loc) { cy_raise(CY_E_INDEX, loc, "index out of range"); }
void cy_fail_index_of(i64 i, i64 len, const CyLoc* loc, const char* text) { cy_raise(CY_E_INDEX, loc, "%s", text); }
void cy_fail_overflow(const CyLoc* loc) { cy_raise(CY_E_OVERFLOW, loc, "integer overflow"); }
void cy_fail_zerodiv(const CyLoc* loc) { cy_raise(CY_E_ZERODIV, loc, "division by zero"); }
#define TRY(stmt) ({ const char* volatile e_ = err; if (!__builtin_setjmp(catcher)) { (void)(stmt); e_ = NULL; } e_; })
static int g_argc;
static char** g_argv;
#else
static void arena_reset(void) {}
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1 };
#define EXC(i, parent) { 0, CY_RECORD, sizeof(CyExc), 2, exc_ptrs, parent, 0, 0 }
const CyType cy_types[] = { CY_BUILTIN_TYPES, EXC(0, 0), EXC(1, 16), EXC(2, 16), EXC(3, 16), EXC(4, 16), EXC(5, 16), EXC(6, 16), EXC(7, 16),
  EXC(8, 16), EXC(9, 16), EXC(10, 16), EXC(11, 16), EXC(12, 16), EXC(13, 16), EXC(14, 16), EXC(15, 16), EXC(16, 16), EXC(17, 16),
  EXC(18, 16), EXC(19, 24), EXC(20, 24), EXC(21, 24), EXC(22, 24), EXC(23, 24), EXC(24, 24), EXC(25, 24), EXC(26, 24), EXC(27, 17), EXC(28, 0) };
const u32 cy_type_count = 16 + CY_E_COUNT;
const u32 cy_exc_tid[CY_E_COUNT] = { 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44 };
_Static_assert(CY_E_COUNT == 29, "a new kind of error needs a row in both tables");
static CyS root[2];
void** const cy_globals[] = { (void**)((char*)&root[0] + 1), (void**)((char*)&root[1] + 1) };
const u32 cy_global_count = 2;
const CyFuncInfo cy_funcs[1] = { { 0, 0, 0, 0 } };
const u32 cy_func_count = 0;
static const char* describe(const CyExc* e) {
  snprintf(err, sizeof err, "%s: %.*s", exc_names[e->h.tid - 16], (int)cy_s_size(e->message), CY_S_DATA(e->message));
  return err;
}
#define TRY(stmt) ({ CyHandler h_; const char* volatile e_ = NULL; if (CY_TRY(h_)) { (void)(stmt); CY_POP(h_); } else e_ = describe(h_.exc); e_; })
#define g_argc cy_argc
#define g_argv cy_argv
#endif

/* ------------------------------------------------------------------ helpers */

static int failures;
#define CHECK(c) ((c) ? (void)0 : (void)(failures++ < 20 && printf("%s:%d: failed: %s\n", __FILE__, __LINE__, #c)))

static u64 rng = 1;
static u64 rnd(void) { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return rng * 0x2545F4914F6CDD1Dull; }
static i64 below(i64 n) { return (i64)((rnd() >> 1) % (u64)n); }
static bool one_in(i64 n) { return below(n) == 0; }

static f64 now(void) {
#ifdef _WIN32
  LARGE_INTEGER c, f;
  QueryPerformanceCounter(&c); QueryPerformanceFrequency(&f);
  return (f64)c.QuadPart / (f64)f.QuadPart;
#else
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (f64)t.tv_sec + (f64)t.tv_nsec * 1e-9;
#endif
}

/* A constant, as the compiler writes them */
static CyS constant(const char* z, i64 n) {
  CyS s = cy_s_lit(z, (size_t)n);
  i64 conts = 0;
  for (i64 i = 0; i < n; i++) conts += ((u8)z[i] & 0xC0) == 0x80;
  if (n > 15) s.b |= (u64)conts << 36;
  return s;
}
#define S(lit) constant(lit, sizeof(lit) - 1)
#define CH(c) cy_s_char(c)
#define LEN(s) cy_s_size(s)
#define DATA(s) CY_S_DATA(s)
static bool is(CyS s, const char* z) { return LEN(s) == (i64)strlen(z) && memcmp(DATA(s), z, (size_t)LEN(s)) == 0; }
/* What every text must be: short exactly when it has room in 15 bytes, unused bytes 0, the right number of continuation bytes or none */
static bool sound(CyS s) {
  const i64 n = LEN(s);
  const char* p = DATA(s);
  i64 conts = 0;
  for (i64 i = 0; i < n; i++) conts += ((u8)p[i] & 0xC0) == 0x80;
  if (cy_s_short(s)) {
    for (i64 i = n; i < 15; i++) if (p[i]) return false;
    return s.b >> 56 == (u64)(0x80 | n) && cy_str_len(s) == n - conts;
  }
  const u64 c = CY_S_CONT(s.b);
  if (s.b & CY_S_WHOLE && (((uintptr_t)p & 7) != 0 || ((const CyObj*)(const void*)(p - 8))->tid != CY_T_BYTES || s.b & CY_S_ROOM)) return false;
  return n > 15 && !(s.b >> 63) && (c == CY_S_MANY ? n > 60000 && conts : c == (u64)conts) && cy_str_len(s) == n - conts;
}
static bool fails(const char* e, const char* want) { return e && strcmp(e, want) == 0; }

/* A text whose bytes are not in an object */
static CY_UNUSED CyS raw_text(const char* p, i64 n, i64 conts) { return n <= 15 ? cy_str_new(p, n) : CY_SL(p, (u64)n | (u64)conts << 36); }

/* Strings whose bytes touch an inaccessible page, to catch reads outside of them */
enum { GUARDED = 16, ROOM = 1 << 16 };
static char* guarded[GUARDED];
static int guard_next;
static void guard_init(void) {
  for (int i = 0; i < GUARDED; i++) {
#ifdef _WIN32
    char* p = VirtualAlloc(NULL, ROOM * 3, MEM_RESERVE, PAGE_NOACCESS);
    VirtualAlloc(p + ROOM, ROOM, MEM_COMMIT, PAGE_READWRITE);
#else
    char* p = mmap(NULL, ROOM * 3, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    mprotect(p + ROOM, ROOM, PROT_READ | PROT_WRITE);
#endif
    guarded[i] = p + ROOM;
  }
}
static CyS guard_str(const char* d, i64 n, bool at_end) {
  int i = guard_next++ % GUARDED;
  char* p = guarded[i] + (at_end ? ROOM - n : 0);
  memcpy(p, d, (size_t)n);
  if (n <= 15) return cy_str_new(p, n);
  i64 conts = 0;
  for (i64 k = 0; k < n; k++) conts += ((u8)p[k] & 0xC0) == 0x80;
  return CY_SL(p, (u64)n | (u64)conts << 36);
}
/* The same text in one of the representations a string can have */
static CyS make(const char* d, i64 n) {
  CyS s;
  i64 cut;
  switch (n && n <= ROOM ? below(7) : 0) {
    case 0: case 1: s = cy_str_new(d, n); break;
    case 2: s = guard_str(d, n, true); break;
    case 3: s = guard_str(d, n, false); break;
    case 4: /* an appended text */
      for (cut = below(n + 1); cut < n && ((u8)d[cut] & 0xC0) == 0x80;) cut++;
      s = cy_str_append(cy_str_new(d, cut), cy_str_new(d + cut, n - cut));
      break;
    case 5: { /* a slice of a text that is a little longer */
      CyS big = cy_str_concat(cy_str_concat(S("x\xC3\xA9"), cy_str_new(d, n)), one_in(2) ? S("y") : S("tail"));
      s = cy_str_slice(big, 2, 2 + cy_str_len(cy_str_new(d, n)), 1, 3, NULL);
      break; }
    default: { /* a slice of a long text */
      CyS big = cy_str_concat(cy_str_concat(cy_str_repeat(S("xyz"), 200, NULL), cy_str_new(d, n)), S("tail"));
      i64 total = cy_str_len(big);
      s = cy_str_slice(big, 600, total - 4, 1, 3, NULL);
    }
  }
  CHECK(sound(s) && LEN(s) == n && !memcmp(DATA(s), d, (size_t)n));
  return s;
}

/* ------------------------------------------------------------------ assertions */

static void test_storage(void) {
  CHECK(cy_str_new("", 0).b == CY_S_TAG(0) && cy_str_new("a", 1).a == 'a' && cy_str_new("a", 1).b == CY_S_TAG(1) && !is(CH(0), ""));
  /* appending never changes an existing text */
  CyS a = cy_str_repeat(S("abcdefgh"), 100, NULL), b = cy_str_append(a, S("1")), c = cy_str_append(b, S("22")), d = cy_str_append(b, S("333"));
  CyS e = cy_str_append(c, c);
  CHECK(LEN(a) == 800 && LEN(b) == 801 && LEN(c) == 803 && LEN(d) == 804 && LEN(e) == 1606);
  CHECK(b.a == c.a && b.a != d.a); /* the first grows in place, the second cannot */
  CHECK(DATA(b)[800] == '1' && memcmp(DATA(c) + 800, "122", 3) == 0 && memcmp(DATA(d) + 800, "1333", 4) == 0);
  CHECK(memcmp(DATA(e), DATA(c), 803) == 0 && memcmp(DATA(e) + 803, DATA(c), 803) == 0);
  /* a C string stays as it is */
  const char* z = cy_cstr(c);
  CyS f = cy_str_append(c, S("zzz"));
  CHECK(strlen(z) == 803 && LEN(f) == 806);
  CyS tail = cy_str_slice(f, 400, 0, 1, 1, NULL);
  z = cy_cstr(tail);
  cy_str_append(f, S("more"));
  CHECK(strlen(z) == 406 && strlen(cy_cstr(S("literal"))) == 7 && !*cy_cstr(S("")));
  /* equal text hashes the same wherever it lives */
  u64 h = cy_str_hash(cy_str_new(DATA(c), LEN(c)));
  CHECK(h == cy_str_hash(c) && h == cy_str_hash(cy_str_slice(f, 0, 803, 1, 3, NULL)) && h != cy_str_hash(d) && h);
  /* the amortised loop */
  for (int way = 0; way < 2; way++) {
    CyS s = S("");
    for (int i = 0; i < 100000; i++) { s = way ? cy_str_concat(s, CH('a' + i % 26)) : cy_str_append(s, CH('a' + i % 26)); if (i % 1000 == 0) CHECK(cy_str_len(s) == i + 1); }
    bool ok = LEN(s) == 100000 && cy_str_len(s) == 100000;
    for (int i = 0; i < 100000; i++) ok &= DATA(s)[i] == 'a' + i % 26;
    CHECK(ok);
    /* a slice extended by an append must not write into its parent */
    CyS p = cy_str_slice(s, 0, 50000, 1, 3, NULL), q = cy_str_append(p, S("!"));
    CHECK(DATA(s)[50000] == 'a' + 50000 % 26 && DATA(q)[50000] == '!');
    arena_reset();
  }
  /* a text and a builder behind it, in all combinations of short, long, empty and with room; what comes out keeps nothing of the builder */
  static const char mixed[] = "0123456789abc\xC3\xA9" "defghijklmnopqrstuvwxyz0123456789";
  for (int n = 0; n <= 40; n++) for (int m = 0; m <= 40; m++) for (int way = 0; way < 4; way++) {
    if (n == 14 || m == 14) continue; /* not in the middle of a character */
    CyS x = cy_str_new(mixed, n), want = cy_str_concat(x, cy_str_new(mixed, m));
    if (way & 1) x = cy_str_append(cy_str_new("", 0), x);
    CySB sb;
    cy_sb_init(&sb);
    cy_sb_lit(&sb, mixed, m);
    if (way == 3) { cy_sb_reserve(&sb, 1000); }
    const CyListU8* l = cy_sb_encode(&sb);
    CHECK(CY_LEN(l) == m && (!m || !memcmp(l->data, mixed, (size_t)m)));
    if (l->data) { const CyS d = cy_decode(l->data, m, NULL); CHECK(sound(d) && LEN(d) == m && !memcmp(DATA(d), mixed, (size_t)m)); }
    const CyS got = cy_str_add(x, &sb, way >= 2);
    memset(sb.inl, 0xEE, sizeof sb.inl);
    CHECK(sound(got) && cy_str_eq(got, want) && cy_str_hash(got) == cy_str_hash(want) && LEN(x) == n && !memcmp(DATA(x), mixed, (size_t)n));
    if (way == 3) arena_reset();
  }
  {
    CyListU8 none = { { CY_T_LIST_U8, 0 }, 0, 0, 0 };
    CySB sb;
    cy_sb_init(&sb);
    cy_sb_bytes(&sb, &none);
    const CyS shown = cy_sb_finish(&sb), decoded = cy_bytes_decode(&none, NULL);
    CHECK(is(shown, "b\'\'") && cy_s_has(decoded) && !cy_s_truth(decoded));
  }
  /* every length around the border between short and long, with every split of it */
  static const char text[] = "0123456789abcdefghijklmnopqrstuvwxyz";
  for (int n = 0; n <= 34; n++) {
    CyS whole = cy_str_new(text, n);
    CHECK(sound(whole) && cy_s_short(whole) == (n <= 15) && cy_str_len(whole) == n && cy_s_truth(whole) == (n > 0) && cy_s_has(whole));
    for (int k = 0; k <= n; k++) {
      CyS x = cy_str_slice(whole, 0, k, 1, 3, NULL), y = cy_str_slice(whole, k, 0, 1, 1, NULL);
      CHECK(sound(x) && sound(y) && LEN(x) == k && LEN(y) == n - k && !memcmp(DATA(x), text, (size_t)k) && !memcmp(DATA(y), text + k, (size_t)(n - k)));
      CyS joined = cy_str_concat(x, y), grown = cy_str_append(x, y);
      CHECK(sound(joined) && sound(grown) && cy_str_eq(joined, whole) && cy_str_eq(whole, grown) && cy_str_hash(joined) == cy_str_hash(whole) && !cy_str_cmp(joined, grown));
      CHECK(k == n || (!cy_str_eq(x, whole) && !cy_str_eq(whole, x) && cy_str_lt(x, whole) && !cy_str_lt(whole, x) && cy_str_cmp(whole, x) > 0));
      CHECK(cy_str_startswith(whole, x) && cy_str_endswith(whole, y) && cy_str_contains(whole, x) && cy_str_contains(whole, y));
    }
  }
  /* zero bytes count */
  CHECK(!cy_str_eq(S("a"), S("a\0")) && cy_str_lt(S("a"), S("a\0")) && cy_str_lt(S("a\0"), S("a\0\0")) && !cy_str_eq(S(""), S("\0")) && cy_str_lt(S(""), S("\0")));
  CHECK(!cy_str_contains(S("ab"), S("\0")) && cy_str_contains(S("a\0b"), S("\0")) && cy_str_len(S("\0\0")) == 2 && cy_str_hash(S("\0")) != cy_str_hash(S("")));
  CHECK(cy_str_lt(S("abcdefgh"), S("abcdefgh\0ijklmnopqrstuvw")) && cy_str_lt(S("abcdefgh\0"), S("abcdefgh\0ijklmnopqrstuvw")));
  CHECK(cy_str_eq(CY_S_NONE, CY_S_NONE) && !cy_str_eq(CY_S_NONE, S("")) && !cy_str_eq(S(""), CY_S_NONE) && !cy_str_eq(CY_S_NONE, a) && !cy_s_truth(CY_S_NONE));
}

static int cmp_u64(const void* a, const void* b) { u64 x, y; memcpy(&x, a, 8); memcpy(&y, b, 8); return (x > y) - (x < y); }
/* No collisions among similar short strings, and the low bits (which dict uses) are spread evenly. */
static void test_hash(void) {
  enum { N = 300000, BUCKETS = 1 << 12 };
  static u64 h[N];
  static int count[BUCKETS];
  char t[80];
  for (int kind = 0; kind < 4; kind++) {
    memset(count, 0, sizeof count);
    for (int i = 0; i < N; i++) {
      int n = 0;
      if (kind == 0) n = snprintf(t, sizeof t, "%d", i);
      else if (kind == 1) n = snprintf(t, sizeof t, "key_number_%d_with_a_rather_long_common_suffix_0123456789abcdef", i);
      else if (kind == 2) n = snprintf(t, sizeof t, "key%08d", i);
      else for (int k = i; k >= 0; k = k / 64 - 1) t[n++] = (char)('A' + k % 64); /* all strings of 1, 2, 3... characters */
      h[i] = cy_str_hash(guard_str(t, n, true));
      count[h[i] % BUCKETS]++;
      if (i % 1000 == 0) arena_reset();
    }
    f64 chi = 0, mean = (f64)N / BUCKETS;
    for (int i = 0; i < BUCKETS; i++) chi += (count[i] - mean) * (count[i] - mean) / mean;
    qsort(h, N, 8, cmp_u64);
    int same = 0;
    for (int i = 1; i < N; i++) same += h[i] == h[i - 1];
    CHECK(same <= (kind == 1 ? 40 : 0) && chi > BUCKETS - 600 && chi < BUCKETS + 600); /* long texts: 32 bits, so about 10 of them */
  }
}

static void test_builder(void) {
  CySB sb;
  cy_sb_init(&sb);
  for (int i = 0; i < 5000; i++) { cy_sb_i64(&sb, i); cy_sb_lit(&sb, ",", 1); }
  CyS s = cy_sb_finish(&sb);
  CyListStr* l = cy_str_split(s, S(","), -1, NULL);
  bool ok = CY_LEN(l) == 5001;
  for (int i = 0; i < 5000 && ok; i++) ok = cy_parse_int(l->data[i], 10, NULL) == i;
  CHECK(ok);
  cy_sb_lit(&sb, "again", 5); /* the builder can be reused and does not touch the finished string */
  CHECK(is(cy_sb_finish(&sb), "again") && DATA(s)[0] == '0' && DATA(s)[1] == ',');
  cy_sb_bool(&sb, true); cy_sb_bool(&sb, false); cy_sb_ptr(&sb, (void*)0x1f0);
  CHECK(is(cy_sb_finish(&sb), "TrueFalse0x1f0"));
  cy_sb_i64(&sb, INT64_MIN); cy_sb_lit(&sb, " ", 1); cy_sb_u64(&sb, UINT64_MAX); cy_sb_lit(&sb, " ", 1); cy_sb_i64(&sb, 0);
  CHECK(is(cy_sb_finish(&sb), "-9223372036854775808 18446744073709551615 0"));
}

static __attribute__((noinline)) bool int_is(CyS s, i64 want) { static i64 v; return !TRY(v = cy_parse_int(s, 10, NULL)) && v == want; }
static __attribute__((noinline)) bool int_fails(const char* z) { return TRY(cy_parse_int(cy_str_new(z, (i64)strlen(z)), 10, NULL)) != NULL; }
static void test_numbers(void) {
  static i64 v = 0;
  CHECK(!TRY(v = cy_ipow(-2, 63, NULL)) && v == INT64_MIN);
  CHECK(!TRY(v = cy_ipow(3, 39, NULL)) && v == 4052555153018976267);
  CHECK(!TRY(v = cy_ipow(-1, INT64_MAX, NULL)) && v == -1);
  CHECK(!TRY(v = cy_ipow(0, 0, NULL)) && v == 1);
  CHECK(TRY(cy_ipow(3, 40, NULL)) && TRY(cy_ipow(2, 63, NULL)) && TRY(cy_ipow(2, INT64_MAX, NULL)) && TRY(cy_ipow(2, -1, NULL)));
  CHECK(!TRY(v = cy_shl(-1, 63, NULL)) && v == INT64_MIN);
  CHECK(TRY(cy_shl(1, 63, NULL)) && TRY(cy_shl(1, 64, NULL)) && fails(TRY(cy_shl(1, -1, NULL)), "ValueError: negative shift count"));
  CHECK(!TRY(v = cy_f2i(-0x1p63, NULL)) && v == INT64_MIN);
  CHECK(TRY(cy_f2i(0x1p63, NULL)) && fails(TRY(cy_f2i(NAN, NULL)), "ValueError: cannot convert float NaN to integer"));
  CHECK(fails(TRY(cy_round_i(-INFINITY, NULL)), "OverflowError: cannot convert float infinity to integer"));
  CHECK(cy_round_i(0.5, NULL) == 0 && cy_round_i(1.5, NULL) == 2 && cy_round_i(-2.5, NULL) == -2 && cy_round_i(0.49999999999999994, NULL) == 0);
  CHECK(cy_round_i(4503599627370497.0, NULL) == 4503599627370497);
  CHECK(cy_parse_int(S("9223372036854775807"), 10, NULL) == INT64_MAX && cy_parse_int(S("-9223372036854775808"), 10, NULL) == INT64_MIN);
  CHECK(TRY(cy_parse_int(S("9223372036854775808"), 10, NULL)));
  CHECK(cy_parse_int(S("\xD9\xA1\xD9\xA2\xD9\xA3"), 10, NULL) == 123); /* Arabic-Indic digits */
  CHECK(TRY(cy_round_n(1.7e308, -308)));
  /* the short path of int() must reject what the general one rejects */
  static const char* const bad[] = { "", "-", "+", " ", "--1", "1-", "12345678-", "-1234567x", "1234567890123456/", "12:4", "1 2", "1__2", "_1", "\xD9\xA1x" };
  for (int i = 0; i < (int)(sizeof bad / sizeof *bad); i++) CHECK(int_fails(bad[i]));
  for (i64 p = 1, k = 0; k < 19; k++, p *= k < 19 ? 10 : 1)
    for (i64 d = -1; d <= 1; d++) {
      char t[32];
      i64 want = (k & 1 ? -1 : 1) * (p * 7 + d);
      int n = snprintf(t, sizeof t, "%lld", (long long)want);
      CHECK(int_is(guard_str(t, n, k & 2), want));
    }
  CySB sb; /* no string may hold a surrogate */
  cy_sb_init(&sb);
  CHECK(TRY(cy_chr(0xD800, NULL)) && TRY(cy_fmt_i64(&sb, 0xDFFF, S("c"), NULL)) && !TRY(cy_fmt_i64(&sb, 0xE000, S("c"), NULL)));
}

static void test_index(void) {
  /* a long mixed string, indexed forwards, backwards and at random */
  enum { N = 20000 };
  static u32 want[N];
  CySB sb;
  cy_sb_init(&sb);
  for (int i = 0; i < N; i++) {
    static const u32 set[] = { 'a', 0x627, 0x20AC, 0x1F600, 'z', 0xE9 };
    want[i] = set[below(6)];
    cy_sb_str(&sb, cy_chr(want[i], NULL));
  }
  CyS s = cy_sb_finish(&sb);
  bool ok = cy_str_len(s) == N;
  for (i64 i = 0; i < N; i++) ok &= cy_ord(cy_str_at(s, i, NULL), NULL) == want[i];
  for (i64 i = 1; i <= N; i++) ok &= cy_ord(cy_str_at(s, -i, NULL), NULL) == want[N - i];
  for (int k = 0; k < 100000; k++) { i64 i = below(N); ok &= cy_ord(cy_str_at(s, i, NULL), NULL) == want[i]; }
  CHECK(ok);
  i64 n = 0;
  for (i64 pos = 0; pos < LEN(s); n++) ok &= cy_ord(cy_str_next(s, &pos), NULL) == want[n];
  CHECK(ok && n == N);
  CHECK(TRY(cy_str_at(s, N, NULL)) && TRY(cy_str_at(s, -N - 1, NULL)) && TRY(cy_str_at(S(""), 0, NULL)));
  for (int k = 0; k < 2000; k++) {
    i64 lo = below(N), hi = lo + below(N - lo);
    CyS t = cy_str_slice(s, lo, hi, 1, 3, NULL);
    ok &= cy_str_len(t) == hi - lo && (hi == lo || (cy_ord(cy_str_at(t, 0, NULL), NULL) == want[lo] && cy_ord(cy_str_at(t, -1, NULL), NULL) == want[hi - 1]));
  }
  CHECK(ok);
}

/* Several long strings of different density indexed by turns: more than the position cache holds, in steps of every size. */
static void test_index_many(i64 steps) {
  enum { NS = 6 };
  static u32* cps[NS];
  static i64* off[NS];
  static const i64 count[NS] = { 100, 130, 700, 5000, (1 << 16) - 3, 200190 }; /* the last mark is far from the end */
  CyS s[NS];
  __asm__ volatile("" : : "r"(s) : "memory");
  i64 at[NS] = { 0 };
  bool ok = true;
  for (int k = 0; k < NS; k++) {
    i64 n = count[k];
    CySB sb;
    cy_sb_init(&sb);
    cps[k] = malloc((size_t)n * 4); off[k] = malloc((size_t)(n + 1) * 8);
    for (i64 i = 0; i < n; i++) {
      u32 c = k == 5 && i < n / 2 ? 0x1F600 : k == 4 && i > n / 2 ? 'q' : (u32[]){ 'a', 0x627, 0x4E00, 0x1F600 }[below(4)] + (u32)below(20);
      cps[k][i] = c; off[k][i] = sb.len;
      cy_sb_str(&sb, cy_chr(c, NULL));
    }
    off[k][n] = sb.len;
    s[k] = cy_sb_finish(&sb);
  }
  for (i64 z = 0; z < steps; z++) {
    int k = (int)(one_in(3) ? below(NS) : z / 2000 % NS);
    i64 n = count[k], i = at[k] + (i64[]){ 1, -1, below(130) - 65, below(700) - 350, below(2 * n) - n, n - below(300) - at[k] }[below(6)];
    i = i < 0 ? 0 : i >= n ? n - 1 : i;
    for (i64 left = below(20); left >= 0 && i < n; left--, i++) ok &= cy_ord(cy_str_at(s[k], one_in(8) ? i - n : i, NULL), NULL) == cps[k][i];
    if (i == n) i = 0;
    at[k] = i;
    if (one_in(4)) {
      i64 hi = i + below(one_in(5) ? n - i + 1 : n - i < 200 ? n - i + 1 : 200);
      CyS t = cy_str_slice(s[k], i, hi, 1, 3, NULL);
      ok &= LEN(t) == off[k][hi] - off[k][i] && !memcmp(DATA(t), DATA(s[k]) + off[k][i], (size_t)LEN(t)) && cy_str_len(t) == hi - i;
    }
  }
  CHECK(ok);
  for (int k = 0; k < NS; k++) { free(cps[k]); free(off[k]); }
}

/* Needles and texts that make naive search quadratic must stay linear. */
static void test_search_time(void) {
  enum { N = 1 << 20, M = 1 << 14 };
  char *h = malloc(N), *n = malloc(M);
  f64 t = (f64)clock() / CLOCKS_PER_SEC; /* time of the processor: other programs do not count */
  for (int kind = 0; kind < 4; kind++) {
    memset(h, 'a', N); memset(n, 'a', M);
    if (kind == 0) n[M / 2] = 'b';
    if (kind == 1) n[M - 2] = 'b';
    if (kind == 2) n[1] = 'b';
    if (kind == 3) for (int i = 0; i < N; i++) { h[i] = i & 1 ? 'a' : 'b'; if (i < M) n[i] = i == M / 2 ? 'c' : i & 1 ? 'a' : 'b'; }
    CyS hs = cy_str_new(h, N), ns = cy_str_new(n, M);
    CHECK(cy_str_find(hs, ns, 0) == -1 && cy_str_rfind(hs, ns) == -1);
    memcpy(h + N - M - 5, n, M);
    hs = cy_str_new(h, N);
    CHECK(cy_str_find(hs, ns, 0) == N - M - 5 && cy_str_rfind(hs, ns) == N - M - 5);
  }
  t = (f64)clock() / CLOCKS_PER_SEC - t;
  if (t > 1) { failures++; printf("search took %.2f s on repetitive input\n", t); }
  free(h); free(n);
}

/* Search, split, join and replace against naive code, on texts whose ends touch an inaccessible page */
static i64 naive_find(const char* h, i64 n, const char* s, i64 m, int dir) {
  for (i64 i = dir > 0 ? 0 : n - m; i >= 0 && i + m <= n; i += dir) if (!memcmp(h + i, s, (size_t)m)) return i;
  return -1;
}
static i64 naive_count(const char* h, i64 n, const char* s, i64 m) {
  i64 c = 0;
  for (i64 i = 0; i + m <= n;) if (memcmp(h + i, s, (size_t)m)) i++; else { c++; i += m; }
  return c;
}
static void test_search(i64 steps) {
  static char h[20100], s[20100];
  for (i64 k = 0; k < steps; k++) {
    if (k % 64 == 0) arena_reset();
    i64 n = one_in(30) ? below(20000) : below(one_in(3) ? 600 : 90), letters = below(3) + 1, period = below(40) + 1;
    int style = (int)below(4); /* 0: periodic, 1: one letter with few exceptions */
    for (i64 i = 0; i < n; i++) h[i] = style == 1 ? 'a' : style == 0 && i >= period ? h[i - period] : (char)('a' + below(letters + 1));
    if (style < 2) for (i64 j = n ? below(5) : 0; j > 0; j--) h[below(n)] = 'b';
    i64 m = below(one_in(10) ? n + 3 : one_in(3) ? 80 : 20);
    if (m <= n && !one_in(8)) { memcpy(s, h + below(n - m + 1), (size_t)m); if (m && one_in(3)) s[below(m)] = "abz"[below(3)]; }
    else for (i64 i = 0; i < m; i++) s[i] = (char)('a' + below(letters + 1));
    CyS a = guard_str(h, n, !one_in(3)), b = guard_str(s, m, !one_in(3));
    i64 count = m ? naive_count(h, n, s, m) : n + 1;
    bool ok = cy_str_find(a, b, 0) == naive_find(h, n, s, m, 1) && cy_str_rfind(a, b) == naive_find(h, n, s, m, -1) && cy_str_count(a, b) == count;
    if (m) {
      CyListStr* l = cy_str_split(a, b, -1, NULL);
      CyS back = cy_str_join(b, l), to = one_in(2) ? S("<\xE2\x82\xAC>") : S("Z"), r = cy_str_replace(a, b, to, -1);
      ok &= CY_LEN(l) == count + 1 && cy_str_eq(back, a) && cy_str_eq(r, cy_str_join(to, l)) && LEN(r) == n + count * (LEN(to) - m) && sound(r) && sound(back);
    }
    CHECK(ok);
  }
}

/* A pool of live strings next to private copies of what they must contain: no operation may change another string, a cached length
   or hash may not be wrong, and a C view stays as it is. */
enum { POOL = 24 };
typedef struct Pool { CyS s[POOL]; const char* z[POOL]; char *want[POOL], *zwant[POOL]; i64 n[POOL]; } Pool;
static i64 naive_len(const char* p, i64 n) { i64 c = 0; for (i64 i = 0; i < n; i++) c += ((u8)p[i] & 0xC0) != 0x80; return c; }
static i64 naive_offset(const char* p, i64 n, i64 i) { i64 b = 0; for (; i > 0; i--) do b++; while (b < n && ((u8)p[b] & 0xC0) == 0x80); return b; }
static void pool_put(Pool* p, i64 i, CyS s, char* want, i64 n) { free(p->want[i]); p->s[i] = s; p->want[i] = want; p->n[i] = n; }
static char* paste(const char* a, i64 n, const char* b, i64 m) { char* r = malloc((size_t)(n + m) + 1); memcpy(r, a, (size_t)n); memcpy(r + n, b, (size_t)m); return r; }
static bool pool_right(const Pool* p, i64 i) {
  const CyS s = p->s[i];
  return LEN(s) == p->n[i] && !memcmp(DATA(s), p->want[i], (size_t)LEN(s)) && sound(s) && (!p->z[i] || !strcmp(p->z[i], p->zwant[i]));
}
static __attribute__((noinline)) void test_pool(i64 steps) {
  Pool pool = { 0 }, *p = &pool; /* on the stack: these are the roots */
  for (int i = 0; i < POOL; i++) pool_put(p, i, S(""), calloc(1, 1), 0);
  for (i64 k = 0; k < steps; k++) {
    i64 i = below(POOL), j = below(POOL), to = one_in(2) ? i : below(POOL), n = p->n[i], m = p->n[j], lo, hi;
    CyS s = p->s[i];
    const char *w = p->want[i], *v = p->want[j];
    switch (below(10)) {
      case 0: {
        static const char* const parts[] = { "a", "xyz ", "0123456789", "\xD8\xA7", "\xE2\x82\xAC", "\xF0\x9F\x98\x80" };
        char t[700];
        i64 len = 0, kinds = one_in(2) ? 3 : 6;
        for (i64 c = below(one_in(6) ? 69 : 12); c > 0; c--) { const char* x = parts[below(kinds)]; memcpy(t + len, x, strlen(x)); len += (i64)strlen(x); }
        pool_put(p, to, cy_str_new(t, len), paste(t, len, "", 0), len);
        break; }
      case 1: case 2: case 3: if (n + m < 100000) pool_put(p, to, one_in(2) ? cy_str_append(s, p->s[j]) : cy_str_concat(s, p->s[j]), paste(w, n, v, m), n + m); break;
      case 4: case 5:
        hi = naive_len(w, n); lo = below(hi + 1); if (!one_in(3)) hi = lo + below(hi - lo + 1);
        s = cy_str_slice(s, lo, hi, 1, 3, NULL);
        lo = naive_offset(w, n, lo); hi = naive_offset(w, n, hi);
        pool_put(p, to, s, paste(w + lo, hi - lo, "", 0), hi - lo);
        break;
      case 6: free(p->zwant[i]); p->z[i] = cy_cstr(s); p->zwant[i] = paste(w, n, "", 1); break;
      case 7: if (n + m < 100000) { CySB sb; cy_sb_init(&sb); cy_sb_str(&sb, s); cy_sb_str(&sb, p->s[j]); pool_put(p, to, cy_sb_finish(&sb), paste(w, n, v, m), n + m); } break;
      case 8: if (n < 50000) pool_put(p, to, cy_str_repeat(s, 2, NULL), paste(w, n, w, n), 2 * n); break;
      default: { /* the hash depends on the bytes only */
        u64 h = cy_str_hash(s);
        CHECK(h == cy_str_hash(cy_str_new(w, n)) && cy_str_eq(s, cy_str_new(w, n)) && cy_str_len(p->s[j]) == naive_len(v, m)); }
    }
    CHECK(pool_right(p, i) && pool_right(p, to));
    if (k % 16 == 0) for (i = 0; i < POOL; i++) CHECK(pool_right(p, i));
  }
  for (int i = 0; i < POOL; i++) { free(p->want[i]); free(p->zwant[i]); }
}

#if defined(CY_MT) && !defined(STR_STUB)
static void append_body(void* ctx, i64 lo, i64 hi, i64 chunk) {
  CyS s = *(CyS*)ctx;
  for (i64 i = lo; i < hi; i++) {
    char t[8] = { (char)('A' + i % 26), (char)('A' + chunk % 26) };
    CyS r = cy_str_append(s, cy_str_new(t, 2));
    if (LEN(r) != LEN(s) + 2 || memcmp(DATA(r) + LEN(s), t, 2) || memcmp(DATA(r), DATA(s), (size_t)LEN(s))) __atomic_add_fetch(&failures, 1, __ATOMIC_RELAXED);
    if (cy_ord(cy_str_at(s, 151, NULL), NULL) != 0x628) __atomic_add_fetch(&failures, 1, __ATOMIC_RELAXED);
  }
}
/* Iterations that extend one outer string race for the space behind it. */
static void test_threads(void) {
  for (int k = 0; k < 20; k++) {
    CyS s = cy_str_append(cy_str_repeat(S("\xD8\xA7\xD8\xA8"), 200, NULL), S("x"));
    cy_str_len(s);
    cy_parallel_for(20000, append_body, &s);
    CHECK(LEN(s) == 801);
  }
}
#endif

/* ------------------------------------------------------------------ random cases, checked by the Python program at the end of this file */

static FILE* out;
static CyS rs;
static i64 ri;
static f64 rf;
static CyListStr* rl;

static void put_hex(const char* p, i64 n) { for (i64 i = 0; i < n; i++) fprintf(out, "%02x", (u8)p[i]); }
static void put_s(CyS s) { if (!cy_s_has(s)) { fputs("\tn", out); return; } fputs("\ts", out); put_hex(DATA(s), LEN(s)); }
static void put_i(i64 v) { fprintf(out, "\ti%lld", (long long)v); }
static void put_f(f64 v) { u64 b; memcpy(&b, &v, 8); fprintf(out, "\tf%016llx", (unsigned long long)b); }
static void put_l(const CyListStr* l) {
  fputs("\tl", out);
  for (i64 i = 0; i < CY_LEN(l); i++) { if (i) fputc(',', out); { if (!sound(l->data[i])) { printf("an unsound text in a list\n"); failures++; } put_hex(DATA(l->data[i]), LEN(l->data[i])); } }
  if (!CY_LEN(l)) fputc('-', out);
}
#define DONE(stmt, emit) do { const char* e_ = TRY(stmt); fputs("\t=", out); if (e_) { fputs("\t!", out); put_hex(e_, (i64)strlen(e_)); } else emit; fputc('\n', out); } while (0)
static void put_result(CyS s) { if (!sound(s)) { printf("an unsound text\n"); failures++; } put_s(s); }

static CyS random_str(i64 max) {
  static const char* const sets[] = {
    "ab", "abc \t\n", "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,;'\"\\-_", "01239+-_.eExXoObBinfNaA \t",
    "aB\xC3\xA9\xC3\x89\xC3\x9F\xCE\xA3\xCE\xB1\xCE\x91 '.\xCC\x81", "\xD8\xA7\xD9\x84\xD8\xB9 \xD8\xB1\xD8\xA8" "a\xD9\xA1\xD9\xA2",
    " \t\n\r\v\f\x1C\x1D\x1E\x1F\xC2\x85\xC2\xA0\xE2\x80\xA8\xE2\x80\xA9\xE3\x80\x80\xE2\x80\x83xy\xE2\x82\xAC\xC2\xA9",
    "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ\n\r\xE2\x80\xA8\xC2\x85\xE2\x82\xAC\xC2\xA9",
    "a\xF0\x9F\x98\x80\xF0\x90\x90\x80\xF0\x90\x90\xA8\xEF\xAC\x81\xC7\x85\xE1\xBE\x88\xC4\xB0\xCE\x90\xC5\x89\xE2\x80\x8F\xF3\xA0\x80\x81" };
  static char t[1 << 16];
  const char* set = sets[below((i64)(sizeof sets / sizeof *sets))];
  i64 bytes = (i64)strlen(set), n = one_in(4) ? below(max) : below(max < 24 ? max : 24), len = 0;
  while (n-- > 0 && len < (i64)sizeof t - 4) {
    if (one_in(400)) { /* any code point */
      u32 c = (u32)below(0x110000);
      if (c - 0xD800 < 0x800) continue;
      CyS x = cy_chr(c, NULL);
      memcpy(t + len, DATA(x), (size_t)LEN(x));
      len += LEN(x);
      continue;
    }
    i64 i = below(bytes);
    while (((u8)set[i] & 0xC0) == 0x80) i--;
    do t[len++] = set[i++]; while (i < bytes && ((u8)set[i] & 0xC0) == 0x80);
  }
  return make(t, len);
}
/* Often a piece of s, so that searches succeed */
static CyS random_part(CyS s) {
  i64 n = cy_str_len(s);
  if (!n || one_in(4)) return random_str(4);
  i64 lo = below(n), k = one_in(3) ? below(n - lo + 1) : below(n - lo + 1 < 4 ? n - lo + 1 : 4);
  CyS t = cy_str_slice(s, lo, lo + k, 1, 3, NULL);
  return make(DATA(t), LEN(t));
}
static i64 random_i64(void) {
  switch (below(5)) {
    case 0: return below(20) - 10;
    case 1: return below(2000000) - 1000000;
    case 2: return INT64_MAX - below(3);
    case 3: return INT64_MIN + below(3);
    default: return (i64)rnd() >> below(64);
  }
}
static f64 random_f64(void) {
  f64 v;
  char t[64];
  switch (below(9)) {
    case 0: { u64 b = rnd(); memcpy(&v, &b, 8); return v; }
    case 1: return (f64)(below(2000001) - 1000000) / 100;
    case 2: return (f64)(below(2000001) - 1000000) / 1024;
    case 3: snprintf(t, sizeof t, "%lld.%llde%lld", (long long)below(1000), (long long)below(100000), (long long)below(40) - 20); return strtod(t, NULL);
    case 4: return ldexp((f64)(below(3) + 1), (int)below(2100) - 1075);
    case 5: { static const f64 set[] = { 0.0, -0.0, INFINITY, -INFINITY, NAN, 1e16, 1e15, 9999999999999998.0, 1e17, 1e22, 1e23, 0.0001, 0.00001, 5e-324, DBL_MAX, DBL_MIN,
                                           2.5, 0.5, 1.5, 0.125, 99.95, 999.5, 0.05, 9.995 }; return set[below(24)]; }
    case 6: return (f64)random_i64();
    case 7: snprintf(t, sizeof t, "1e%lld", (long long)below(632) - 324); return strtod(t, NULL);
    default: return ldexp((f64)rnd(), -64 - (int)below(8));
  }
}
static CyS random_spec(const char* types) {
  char t[80];
  int n = 0;
#define PICK(set) ((set)[below((i64)sizeof(set) - 1)])
  if (one_in(3)) {
    if (one_in(2)) { if (one_in(4)) n += sprintf(t + n, "\xE2\x82\xAC"); else t[n++] = PICK("*0 x<="); }
    t[n++] = PICK("<>^=");
  }
  if (one_in(4)) t[n++] = PICK("+- ");
  if (one_in(12)) t[n++] = 'z';
  if (one_in(5)) t[n++] = '#';
  if (one_in(4)) t[n++] = '0';
  if (one_in(2)) n += sprintf(t + n, "%d", (int)below(one_in(9) ? 60 : 24));
  if (one_in(4)) t[n++] = PICK(",_");
  if (one_in(2)) n += sprintf(t + n, ".%d", (int)below(one_in(8) ? 60 : 12));
  if (!one_in(4)) t[n++] = types[below((i64)strlen(types))];
  if (one_in(40)) t[n++] = PICK("dsz. q");
  return cy_str_new(t, n);
}
static CyS random_number_text(bool real) {
  char t[200];
  int n = 0;
  if (one_in(8)) return random_str(30);
  if (one_in(6)) t[n++] = ' ';
  if (one_in(4)) t[n++] = PICK("+-");
  if (!real) {
    if (one_in(4)) { t[n++] = '0'; t[n++] = PICK("xXoObB"); }
    for (i64 k = below(one_in(3) ? 24 : 8) + 1; k > 0; k--) { t[n++] = PICK("0123456789abcdefABCDEF0123456789"); if (one_in(12)) t[n++] = '_'; }
  } else {
    if (one_in(20)) n += sprintf(t + n, "%s", (const char*[]){ "inf", "Infinity", "nAn", "infi" }[below(4)]);
    else if (one_in(6)) { /* halfway between two doubles, or just beside it */
      int zeros = (int)below(12);
      n += sprintf(t + n, "%llu%.*s", (((unsigned long long)rnd() >> 12 | 1ull << 52) * 2 + 1) << below(10), zeros, "000000000000");
      if (one_in(3)) { t[n - 1]--; if (t[n - 1] < '0') t[n - 1] = '1'; else t[n++] = '9', zeros++; }
      n += sprintf(t + n, "e%d", one_in(5) ? (int)below(600) - 330 : -zeros);
    }
    else {
      i64 most = one_in(3) ? 60 : 9;
      for (i64 k = below(most); k > 0; k--) t[n++] = PICK("01234567890000");
      if (one_in(2)) { t[n++] = '.'; for (i64 k = below(most); k > 0; k--) t[n++] = PICK("0123456789999"); }
      if (one_in(30)) t[n++] = '_';
      if (one_in(2)) n += sprintf(t + n, "%c%s%d", PICK("eE"), (const char*[]){ "", "-", "+" }[below(3)], (int)below(one_in(2) ? 30 : 345));
    }
  }
  if (one_in(8)) t[n++] = PICK(" \n\tx");
  return make(t, n);
}

static void random_case(void) {
  CyS s, t, u; /* on the stack for the collector, not in registers for longjmp */
  __asm__ volatile("" : : "r"(&s), "r"(&t), "r"(&u) : "memory");
  static i64 i, j, k;
  static int has;
  static f32 w;
#define OP(name) fputs(name, out)
  switch (below(34)) {
    case 0: s = random_str(300); OP("upper"); put_s(s); DONE(rs = cy_str_upper(s), put_result(rs)); break;
    case 1: s = random_str(300); OP("lower"); put_s(s); DONE(rs = cy_str_lower(s), put_result(rs)); break;
    case 2: s = random_str(300); OP("title"); put_s(s); DONE(rs = cy_str_title(s), put_result(rs)); break;
    case 3: s = random_str(300); OP("capitalize"); put_s(s); DONE(rs = cy_str_capitalize(s), put_result(rs)); break;
    case 4: s = random_str(200); t = one_in(3) ? CY_S_NONE : random_part(s); i = below(3) + 1; OP("strip"); put_s(s); put_s(t); put_i(i);
      DONE(rs = cy_str_strip(s, t, (int)i), put_result(rs)); break;
    case 5: s = random_str(600); t = random_part(s); u = random_str(6); i = one_in(2) ? -1 : below(5); OP("replace"); put_s(s); put_s(t); put_s(u); put_i(i);
      DONE(rs = cy_str_replace(s, t, u, i), put_result(rs)); break;
    case 6: s = random_str(2000); t = one_in(3) ? CY_S_NONE : random_part(s); i = one_in(2) ? -1 : below(6); OP("split"); put_s(s); put_s(t); put_i(i);
      DONE(rl = cy_str_split(s, t, i, NULL), put_l(rl)); break;
    case 7: s = random_str(500); OP("splitlines"); put_s(s); DONE(rl = cy_str_splitlines(s), put_l(rl)); break;
    case 8: s = random_str(2000); t = random_part(s); i = one_in(2) ? 0 : below(60) - 30; OP("find"); put_s(s); put_s(t); put_i(i);
      DONE(ri = cy_str_find(s, t, i), put_i(ri)); break;
    case 9: s = random_str(2000); t = random_part(s); OP("rfind"); put_s(s); put_s(t); DONE(ri = cy_str_rfind(s, t), put_i(ri)); break;
    case 10: s = random_str(2000); t = random_part(s); OP("count"); put_s(s); put_s(t); DONE(ri = cy_str_count(s, t), put_i(ri)); break;
    case 11: s = random_str(60); t = random_part(s); OP("index"); put_s(s); put_s(t); DONE(ri = cy_str_index(s, t, NULL), put_i(ri)); break;
    case 12: s = random_str(60); t = one_in(3) ? make(DATA(s), LEN(s)) : random_part(s); OP("relate"); put_s(s); put_s(t);
      DONE(ri = cy_str_contains(s, t) | cy_str_startswith(s, t) << 1 | cy_str_endswith(s, t) << 2 | cy_str_eq(s, t) << 3 |
           (cy_str_hash(s) == cy_str_hash(t)) << 4 | (cy_str_cmp(s, t) + 1) << 5, put_i(ri)); break;
    case 13: s = random_str(one_in(4) ? 5 : 50); OP("is"); put_s(s);
      DONE((ri = 0, ({ for (int b = 0; b < 6; b++) ri |= (i64)cy_str_is(s, b) << b; })), put_i(ri)); break;
    case 14: case 15:
      s = random_str(1500); k = cy_str_len(s); has = (int)below(4);
      i = one_in(6) ? random_i64() : below(2 * k + 4) - k - 2; j = one_in(6) ? random_i64() : below(2 * k + 4) - k - 2;
      k = one_in(3) ? 1 : one_in(3) ? -1 : one_in(20) ? random_i64() : below(9) - 4;
      OP("slice"); put_s(s); put_i(i); put_i(j); put_i(k); put_i(has); DONE(rs = cy_str_slice(s, i, j, k, has, NULL), put_result(rs)); break;
    case 16: s = random_str(50); i = below(80); t = one_in(9) ? random_str(3) : one_in(3) ? S("\xE2\x82\xAC") : S("*"); j = below(3);
      OP("pad"); put_s(s); put_i(i); put_s(t); put_i(j); DONE(rs = cy_str_pad(s, i, t, (int)j, NULL), put_result(rs)); break;
    case 17: s = one_in(2) ? random_number_text(false) : random_str(50); i = below(80); OP("zfill"); put_s(s); put_i(i); DONE(rs = cy_str_zfill(s, i), put_result(rs)); break;
    case 18: s = random_str(100); i = below(one_in(4) ? 90 : 5) - 1; OP("repeat"); put_s(s); put_i(i); DONE(rs = cy_str_repeat(s, i, NULL), put_result(rs)); break;
    case 19: { CyListStr* l = cy_str_split(random_str(900), one_in(2) ? S("a") : CY_S_NONE, -1, NULL); s = random_str(5); OP("join"); put_s(s); put_l(l);
      DONE(rs = cy_str_join(s, l), put_result(rs)); break; }
    case 20: s = random_str(300); t = random_str(300); OP("concat"); put_s(s); put_s(t); DONE(rs = one_in(2) ? cy_str_append(s, t) : cy_str_concat(s, t), put_result(rs)); break;
    case 21: s = random_str(300); t = random_part(s); OP("remove"); put_s(s); put_s(t); DONE(rs = cy_str_concat(cy_str_concat(cy_str_removeprefix(s, t), S("|")), cy_str_removesuffix(s, t)), put_result(rs)); break;
    case 22: { CySB sb; cy_sb_init(&sb); s = random_str(300); OP("repr"); put_s(s); DONE((cy_sb_repr(&sb, s), rs = cy_sb_finish(&sb)), put_result(rs)); break; }
    case 23: { /* bytes, valid or not */
      s = random_str(80);
      CyListU8* b = cy_str_encode(s);
      if (one_in(2)) for (i = 0; i < CY_LEN(b); i++) if (one_in(20)) b->data[i] = (u8)rnd();
      if (CY_LEN(b) && one_in(4)) CY_SET_LEN(b, CY_LEN(b) - 1);
      fputs("decode\tb", out); put_hex((char*)b->data, CY_LEN(b)); DONE(rs = cy_bytes_decode(b, NULL), put_result(rs));
      fputs("lossy\tb", out); put_hex((char*)b->data, CY_LEN(b)); DONE(rs = cy_str_new_lossy((char*)b->data, CY_LEN(b)), put_result(rs)); break; }
    case 24: s = random_number_text(false); i = one_in(2) ? 10 : one_in(2) ? 0 : one_in(3) ? 16 : below(40) - 1; OP("int"); put_s(s); put_i(i);
      DONE(ri = cy_parse_int(s, i, NULL), put_i(ri)); break;
    case 25: case 26: s = random_number_text(true); OP("float"); put_s(s); DONE(rf = cy_parse_float(s, NULL), put_f(rf)); break;
    case 27: case 28: { CySB sb; cy_sb_init(&sb); f64 v = random_f64(); OP("reprf"); put_f(v); DONE((cy_sb_f64(&sb, v), rs = cy_sb_finish(&sb)), put_s(rs));
      u32 b = (u32)rnd(); memcpy(&w, &b, 4); if (one_in(2)) w = (f32)v; /* f32 */
      OP("reprf32"); put_f(w); DONE((cy_sb_f32(&sb, w), rs = cy_sb_finish(&sb)), put_s(rs)); break; }
    case 29: { CySB sb; cy_sb_init(&sb); rf = random_f64(); s = random_spec("eEfFgG%nd");
      if (one_in(6)) { /* a tie: one digit less than the integer has, which ends in 5 */
        char t[32];
        i64 digits = below(12) + 2, low = 1;
        for (i = 1; i < digits; i++) low *= 10;
        rf = (f64)((low + below(low * 9)) / 10 * 10 + 5);
        for (i = below(4); i > 0; i--) rf *= 10;
        s = cy_str_new(t, one_in(2) ? sprintf(t, ".%de", (int)digits - 2) : sprintf(t, ".%dg", (int)digits - 1));
      }
      OP("fmtf"); put_f(rf); put_s(s); DONE((cy_fmt_f64(&sb, rf, s, NULL), rs = cy_sb_finish(&sb)), put_s(rs)); break; }
    case 30: { CySB sb; cy_sb_init(&sb); i = random_i64(); s = random_spec("dbxXocnfge%"); OP("fmti"); put_i(i); put_s(s); DONE((cy_fmt_i64(&sb, i, s, NULL), rs = cy_sb_finish(&sb)), put_s(rs));
      if (i < 0) { OP("fmtu"); put_i(i); put_s(s); DONE((cy_fmt_u64(&sb, (u64)i, s, NULL), rs = cy_sb_finish(&sb)), put_s(rs)); } break; }
    case 31: { CySB sb; cy_sb_init(&sb); s = random_str(40); t = random_spec("sssd"); OP("fmts"); put_s(s); put_s(t); DONE((cy_fmt_str(&sb, s, t, NULL), rs = cy_sb_finish(&sb)), put_s(rs)); break; }
    case 32: { f64 v = random_f64(); i = one_in(6) ? below(700) - 350 : below(20) - 5; OP("round"); put_f(v); put_i(i); DONE(rf = cy_round_n(v, i), put_f(rf));
      OP("roundi"); put_f(v); DONE(ri = cy_round_i(v, NULL), put_i(ri)); OP("trunc"); put_f(v); DONE(ri = cy_f2i(v, NULL), put_i(ri)); break; }
    default: i = random_i64(); j = one_in(3) ? below(70) - 2 : below(8); OP("arith"); put_i(i); put_i(j);
      DONE(ri = cy_ipow(i, j, NULL), put_i(ri));
      OP("shl"); put_i(i); put_i(j); DONE(ri = cy_shl(i, j, NULL), put_i(ri));
      k = (i64[]){ 2, 8, 16 }[below(3)]; OP("base"); put_i(i); put_i(k); DONE(rs = cy_int_base(i, (int)k), put_result(rs)); break;
  }
}

static bool cross_check(const char* what, i64 n, u64 seed) {
  char cmd[1024];
  snprintf(cmd, sizeof cmd, PYTHON " -c \"import sys;exec(open(r'%s',encoding='utf8').read().split('#CHECKER'+'#')[1])\"", __FILE__);
  fflush(stdout);
  out = popen(cmd, "w");
  if (!out) { printf("cannot start python\n"); return false; }
  static char buf[1 << 16];
  setvbuf(out, buf, _IOFBF, sizeof buf);
  if (!strcmp(what, "unicode")) {
    for (u32 c = 0; c < 0x110000; c++) {
      if (c - 0xD800 < 0x800) continue;
      if (c % 1024 == 0) arena_reset();
      CyS s = cy_chr(c, NULL);
      CySB sb;
      cy_sb_init(&sb);
      i64 bits = 0;
      for (int b = 0; b < 6; b++) bits |= (i64)cy_str_is(s, b) << b;
      cy_sb_repr(&sb, s);
      fputs("cp", out); put_s(s); put_i(bits); put_s(cy_str_upper(s)); put_s(cy_str_lower(s)); put_s(cy_str_title(s)); put_s(cy_sb_finish(&sb));
      put_i(CY_LEN(cy_str_splitlines(s))); put_i(LEN(cy_str_strip(s, CY_S_NONE, 3)));
      CyS sigma = cy_str_lower(cy_str_concat(cy_str_concat(S("A\xCE\xA3"), s), S("A"))); /* final sigma, before and after s */
      put_s(sigma);
      put_s(cy_str_lower(cy_str_concat(cy_str_concat(S("A"), s), S("\xCE\xA3 "))));
      if (TRY(ri = cy_parse_int(s, 10, NULL))) ri = -1;
      put_i(ri);
      fputs("\t=\tn\n", out);
    }
  } else
    for (rng = seed * 0x9E3779B97F4A7C15ull | 1; n > 0; n--) {
      if (n % 256 == 0) arena_reset();
      random_case();
#ifndef STR_STUB
      if (n % 5000 == 0) cy_gc_collect();
#endif
    }
  return pclose(out) == 0;
}

/* The digits printed for a float32 must round-trip, and no shorter or closer decimal may do so. */
static void test_f32(i64 n) {
  i64 bad = 0;
  for (i64 k = 0; k < n; k++) {
    u32 b = n >= (i64)1 << 31 ? (u32)k : (u32)rnd() & 0x7FFFFFFF;
    f32 v, w;
    memcpy(&v, &b, 4);
    if (!(v <= FLT_MAX) || v == 0) continue;
    CySB sb;
    cy_sb_init(&sb);
    cy_sb_f32(&sb, v);
    sb.p[sb.len] = 0;
    w = strtof(sb.p, NULL);
    int digits = 0;
    char d[64];
    for (char* p = sb.p; *p && *p != 'e'; p++) if (*p >= '0' && *p <= '9' && (digits || *p != '0')) d[digits++] = *p;
    while (digits > 1 && d[digits - 1] == '0') digits--;
    bool ok = w == v;
    if (ok && digits > 1) { snprintf(d, sizeof d, "%.*e", digits - 2, v); ok = strtof(d, NULL) != v; } /* the closest shorter one */
    if (ok) { snprintf(d, sizeof d, "%.*e", digits - 1, v); ok = strtof(d, NULL) != v || fabs(strtod(sb.p, NULL) - v) <= fabs(strtod(d, NULL) - v); }
    if (!ok && bad++ < 10) printf("f32 %08x: %s\n", b, sb.p);
  }
  if (bad) { failures++; printf("%lld bad f32 of %lld\n", (long long)bad, (long long)n); }
}

/* ------------------------------------------------------------------ timings */

static volatile i64 sink;
#define BENCH(name, count, body) do { \
    f64 best = 1e9; \
    for (int rep_ = 0; rep_ < 20; rep_++) { arena_reset(); f64 t_ = now(); for (i64 k = 0; k < (count); k++) { body; } t_ = now() - t_; if (t_ < best) best = t_; } \
    printf("%-44s %9.2f ns\n", name, best * 1e9 / (f64)(count)); \
  } while (0)

static void bench(void) {
  enum { N = 20000 };
#ifdef _WIN32
  SetPriorityClass(GetCurrentProcess(), HIGH_PRIORITY_CLASS); /* other work on the machine disturbs less */
#endif
  static f64 rf64[N], dec2[N], ints[N];
  static char text[N][32];
  static CyS texts[N];
  static i64 iv[N];
  CySB sb;
  char t[64];
  for (int i = 0; i < N; i++) {
    do rf64[i] = random_f64(); while (rf64[i] != rf64[i] || fabs(rf64[i]) > DBL_MAX);
    u64 b = rnd() >> 1; memcpy(&rf64[i], &b, 8); if (!(rf64[i] <= DBL_MAX)) rf64[i] = 0.1;
    dec2[i] = (f64)below(10000000) / 100; ints[i] = (f64)below(1000000);
    iv[i] = (i64)rnd() >> below(64);
    int n = snprintf(text[i], 32, "%.17g", i & 1 ? rf64[i] : ldexp((f64)rnd(), -60));
    texts[i] = raw_text(text[i], n, 0);
  }
#define SB(op) cy_sb_init(&sb); op; sink += sb.len
  BENCH("repr f64, random bits", N, SB(cy_sb_f64(&sb, rf64[k])));
  BENCH("repr f64, two decimals", N, SB(cy_sb_f64(&sb, dec2[k])));
  BENCH("repr f64, integers", N, SB(cy_sb_f64(&sb, ints[k])));
  BENCH("  C snprintf %.17g, random bits", N, sink += snprintf(t, 64, "%.17g", rf64[k]));
  BENCH("i64", N, SB(cy_sb_i64(&sb, iv[k])));
  BENCH("  C snprintf %lld", N, sink += snprintf(t, 64, "%lld", (long long)iv[k]));
  CyS f2 = S(".2f"), e6 = S(".6e"), w10 = S(">10,"), f10 = S("10.3f");
  BENCH("format .2f", N, SB(cy_fmt_f64(&sb, dec2[k], f2, NULL)));
  BENCH("  C snprintf %.2f", N, sink += snprintf(t, 64, "%.2f", dec2[k]));
  BENCH("format 10.3f", N, SB(cy_fmt_f64(&sb, dec2[k], f10, NULL)));
  BENCH("format .6e, random bits", N, SB(cy_fmt_f64(&sb, rf64[k], e6, NULL)));
  BENCH("format .6e, two decimals", N, SB(cy_fmt_f64(&sb, dec2[k], e6, NULL)));
  BENCH("  C snprintf %.6e, random bits", N, sink += snprintf(t, 64, "%.6e", rf64[k]));
  BENCH("format >10, (int)", N, SB(cy_fmt_i64(&sb, iv[k], w10, NULL)));
  BENCH("parse float, 17 digits", N, sink += (i64)(cy_parse_float(texts[k], NULL) > 1));
  BENCH("  C strtod", N, sink += (i64)(strtod(text[k], NULL) > 1));
  for (int i = 0; i < N; i++) texts[i] = raw_text(text[i], snprintf(text[i], 32, "%.2f", dec2[i]), 0);
  BENCH("parse float, two decimals", N, sink += (i64)cy_parse_float(texts[k], NULL));
  BENCH("  C strtod", N, sink += (i64)strtod(text[k], NULL));
  for (int i = 0; i < N; i++) texts[i] = raw_text(text[i], snprintf(text[i], 32, "%lld", (long long)iv[i]), 0);
  BENCH("parse int", N, sink += cy_parse_int(texts[k], 10, NULL));
  for (int i = 0; i < N; i++) texts[i] = raw_text(text[i], snprintf(text[i], 32, "%d", (int)below(100000)), 0);
  BENCH("parse int, up to 5 digits", N, sink += cy_parse_int(texts[k], 10, NULL));
  BENCH("round(x, 2)", N, sink += (i64)cy_round_n(dec2[k] * 1.01, 2));
  CyS s = S(""), x = S("x"), hello = S("hello world, "), word = S("dictionary"), key = S("a_dictionary_key"), fox = S("The quick brown fox jumps over the lazy dog");
  BENCH("s += 'x' (20000 times)", N, s = k ? cy_str_append(s, x) : x);
  BENCH("s += 13 characters", N, s = k ? cy_str_append(s, hello) : hello);
  BENCH("concat of two short strings", N, sink += LEN(cy_str_concat(hello, key)));
  BENCH("hash, 10 bytes", N, { __asm__ volatile("" : "+r"(word.a)); sink += (i64)cy_str_hash(word); });
  BENCH("hash, 16 bytes", N, { __asm__ volatile("" : "+r"(key.a)); sink += (i64)cy_str_hash(key); });
  BENCH("hash, 43 bytes", N, { __asm__ volatile("" : "+r"(fox.a)); sink += (i64)cy_str_hash(fox); });
  BENCH("upper, 43 bytes", N, sink += LEN(cy_str_upper(fox)));
  BENCH("split into 9 words", N, sink += CY_LEN(cy_str_split(fox, CY_S_NONE, -1, NULL)));
  BENCH("slice s[4:9]", N, sink += LEN(cy_str_slice(fox, 4, 9, 1, 3, NULL)));
  BENCH("slice s[4:25]", N, sink += LEN(cy_str_slice(fox, 4, 25, 1, 3, NULL)));
  BENCH("s[i] ASCII", N, sink += cy_str_at(fox, k % 43, NULL).a);
  BENCH("f-string: int, float, str", N, { SB(cy_sb_i64(&sb, k); cy_sb_lit(&sb, " ", 1); cy_sb_f64(&sb, dec2[k]); cy_sb_str(&sb, key)); sink += LEN(cy_sb_finish(&sb)); });
  /* long texts */
  enum { L = 1 << 20 };
  static char big[L + 1];
  for (int i = 0; i < L; i++) big[i] = "etaoin shrdlu cmfwyp"[below(20)];
#define LONG(name, count, op) do { f64 best_ = 1e9; for (int r_ = 0; r_ < 20; r_++) { f64 t_ = now(); for (int k = 0; k < (count); k++) { op; } t_ = now() - t_; if (t_ < best_) best_ = t_; } \
    printf("%-44s %9.2f GB/s\n", name, (f64)L * (count) / best_ / 1e9); arena_reset(); } while (0)
  CyS bs = raw_text(big, L, 0);
  CyS miss = S("shrdluetaoinx"), rare = S("Z"), common = S("the end");
  LONG("find, 13 bytes, absent", 20, sink += cy_str_contains(bs, miss));
  LONG("find, 7 bytes, absent", 20, sink += cy_str_contains(bs, common));
  LONG("find, 1 byte, absent", 20, sink += cy_str_contains(bs, rare));
  LONG("  C memchr", 20, sink += memchr(big, 'Z', L) != NULL);
  LONG("  C strstr", 2, sink += strstr(big, "shrdluetaoinx") != NULL);
  LONG("count, 1 byte", 20, sink += cy_str_count(bs, CH('e')));
  LONG("hash", 20, { __asm__ volatile("" : "+r"(bs.a)); sink += (i64)cy_str_hash(bs); });
  LONG("upper", 5, sink += LEN(cy_str_upper(bs)));
  LONG("replace 'e' by 'E'", 5, sink += LEN(cy_str_replace(bs, CH('e'), CH('E'), -1)));
  LONG("replace 'th' by 'TTT'", 5, sink += LEN(cy_str_replace(bs, S("th"), S("TTT"), -1)));
  LONG("split on ' '", 1, sink += CY_LEN(cy_str_split(bs, CH(' '), -1, NULL)));
  LONG("split on white space", 1, sink += CY_LEN(cy_str_split(bs, CY_S_NONE, -1, NULL)));
  CyS lines = cy_str_repeat(S("The quick brown fox jumps over the lazy dog, and then it runs away.\n"), 15420, NULL);
  LONG("splitlines, 68 bytes each", 1, sink += CY_LEN(cy_str_splitlines(lines)));
  LONG("s[::-1]", 5, sink += LEN(cy_str_slice(bs, 0, 0, -1, 0, NULL)));
  /* Arabic text: indexing in a loop and at random */
  CyS ar = cy_str_repeat(S("\xD9\x85\xD8\xB1\xD8\xAD\xD8\xA8\xD8\xA7 \xD8\xA8\xD8\xA7\xD9\x84\xD8\xB9\xD8\xA7\xD9\x84\xD9\x85 "), 40000, NULL);
  char* copy = malloc((size_t)LEN(ar));
  memcpy(copy, DATA(ar), (size_t)LEN(ar));
  CyS as = raw_text(copy, LEN(ar), LEN(ar) - cy_str_len(ar));
  i64 an = cy_str_len(as);
  BENCH("s[i] in a loop, 560000 Arabic characters", an, sink += LEN(cy_str_at(as, k, NULL)));
  BENCH("s[random], the same text", N, sink += cy_str_at(as, (i64)((u64)(k * 7919) % (u64)an), NULL).a);
  BENCH("for c in s, the same text", 1, for (i64 p = 0; p < LEN(as);) sink += cy_str_next(as, &p).a);
  LONG("upper, Arabic (scaled to 1 MB)", 1, sink += LEN(cy_str_upper(as)));
  free(copy);
}

/* ------------------------------------------------------------------ entry */

void cy_user_main(void) {
  cy_text_seeds();
  const char* cmd = g_argc > 1 ? g_argv[1] : "";
  guard_init();
  if (!strcmp(cmd, "bench")) { bench(); return; }
  if (!strcmp(cmd, "f32")) test_f32(g_argc > 2 ? atoll(g_argv[2]) : 40000000);
  else if (!strcmp(cmd, "unicode")) failures += !cross_check("unicode", 0, 0);
  else if (!strcmp(cmd, "fuzz")) {
    rng = (u64)atoll(g_argv[3]) * 0x9E3779B97F4A7C15ull | 1;
    test_search(atoll(g_argv[2]));
    arena_reset();
    test_pool(atoll(g_argv[2]));
  } else if (!strcmp(cmd, "cross")) failures += !cross_check("random", atoll(g_argv[2]), (u64)atoll(g_argv[3]));
  else {
    test_storage();
    test_hash();
    test_builder();
    test_numbers();
    test_index();
    arena_reset();
    test_index_many(100000);
    arena_reset();
    test_search(20000);
    arena_reset();
    test_pool(10000);
    arena_reset();
    test_search_time();
    arena_reset();
#if defined(CY_MT) && !defined(STR_STUB)
    test_threads();
#endif
    test_f32(200000);
    failures += !cross_check("random", 100000, 1);
  }
  printf(failures ? "FAILED (%d)\n" : "ok\n", failures);
  if (failures) { fflush(stdout); exit(1); }
}

#ifdef STR_STUB
int main(int argc, char** argv) {
  g_argc = argc; g_argv = argv;
  arena = calloc(1, arena_cap);
  cy_user_main();
  return 0;
}
#endif

/* The program that recomputes every case (reads them from standard input). The table generator is further down.
#CHECKER#
import math, struct, sys
sys.set_int_max_str_digits(0)
KINDS = {ValueError: "ValueError", TypeError: "TypeError", OverflowError: "OverflowError", IndexError: "IndexError", UnicodeDecodeError: "UnicodeDecodeError", ZeroDivisionError: "ZeroDivisionError"}
def value(t):
    k, x = t[0], t[1:]
    if k == "s": return bytes.fromhex(x).decode()
    if k == "b": return bytes.fromhex(x)
    if k == "i": return int(x)
    if k == "f": return struct.unpack(">d", bytes.fromhex(x))[0]
    if k == "l": return [] if x == "-" else [bytes.fromhex(p).decode() for p in x.split(",")]
    if k == "!": return Failure(bytes.fromhex(x).decode())
class Failure(str): pass
def i64(v):
    if not -2**63 <= v < 2**63: raise OverflowError
    return v
def cut(s, i, j, k, has): return s[slice(i if has & 1 else None, j if has & 2 else None, k)]
def strip(s, c, sides): return s.strip(c) if sides == 3 else s.lstrip(c) if sides == 1 else s.rstrip(c)
def relate(a, b):
    x, y = a.encode(), b.encode()
    return (b in a) | a.startswith(b) << 1 | a.endswith(b) << 2 | (a == b) << 3 | (a == b) << 4 | ((x > y) - (x < y) + 1) << 5
def bits(s): return s.isdigit() | s.isalpha() << 1 | s.isalnum() << 2 | s.isspace() << 3 | s.isupper() << 4 | s.islower() << 5
def fmt(v, spec):
    r = format(v, spec)
    if any("\ud800" <= c < "\ue000" for c in r): raise ValueError("%c arg is a surrogate code point")
    return r
def rounded(v, n):
    return round(v, n)
def power(a, n):
    if n < 0 and a: raise ValueError     # a float in Python; ours has a message of its own
    return i64(a ** n)
def shift(a, n): return i64(a << n)
def base(v, b): return {2: bin, 8: oct, 16: hex}[b](v)
def repr32(v):
    if v != v or v in (math.inf, -math.inf) or v == 0: return repr(v)
    for p in range(1, 10):
        s = "%.*e" % (p - 1, v)
        if struct.unpack("f", struct.pack("f", float(s)))[0] == v: break
    m, e = s.split("e"); neg = m[0] == "-"; m = m.lstrip("-").replace(".", "").rstrip("0"); dp = int(e) + 1
    if -4 < dp <= 16: r = "0." + "0" * -dp + m if dp <= 0 else m.ljust(dp, "0") + ".0" if len(m) <= dp else m[:dp] + "." + m[dp:]
    else: r = m[0] + ("." + m[1:] if len(m) > 1 else "") + "e%+03d" % (dp - 1)
    return "-" * neg + r
OPS = {
    "upper": str.upper, "lower": str.lower, "title": str.title, "capitalize": str.capitalize, "strip": strip,
    "replace": lambda s, a, b, n: s.replace(a, b, n), "split": lambda s, p, n: s.split(p, n), "splitlines": str.splitlines,
    "find": lambda s, p, i: s.find(p, i), "rfind": str.rfind, "count": str.count, "index": str.index, "relate": relate, "is": bits,
    "slice": cut, "pad": lambda s, w, c, m: (s.ljust, s.rjust, s.center)[m](w, c), "zfill": str.zfill, "repeat": lambda s, n: s * n,
    "join": str.join, "concat": lambda a, b: a + b, "remove": lambda s, p: s.removeprefix(p) + "|" + s.removesuffix(p), "repr": repr,
    "decode": lambda b: b.decode(), "lossy": lambda b: b.decode("utf-8", "replace"), "int": lambda s, b: i64(int(s, b)), "float": float,
    "reprf": repr, "reprf32": repr32, "fmtf": fmt, "fmti": fmt, "fmtu": lambda v, s: format(v % 2**64, s), "fmts": fmt,
    "round": rounded, "roundi": lambda v: i64(round(v)), "trunc": lambda v: i64(int(v)), "arith": power, "shl": shift, "base": base }
def codepoint(s, b, up, low, ti, rep, lines, stripped, sigma1, sigma2, digit):
    d = int(s) if s.isdecimal() else -1
    return (b == bits(s) and up == s.upper() and low == s.lower() and ti == s.title() and rep == repr(s) and lines == len(s.splitlines())
            and stripped == len(s.strip().encode()) and sigma1 == ("A\u03a3" + s + "A").lower() and sigma2 == ("A" + s + "\u03a3 ").lower() and digit == d)
seen, bad, errors = 0, 0, 0
for line in sys.stdin.buffer:
    f = line.decode().split(); seen += 1
    eq = f.index("="); op, args, got = f[0], [value(t) for t in f[1:eq]], value(f[eq + 1])
    if op == "cp":
        if not codepoint(*args): bad += 1; print("cp", ascii(args)) if bad < 20 else None
        continue
    try: want = OPS[op](*args)
    except tuple(KINDS) as e: want = Failure(KINDS[type(e)] + ": " + str(e)); errors += 1
    ok = type(got) is type(want) and (got == want or got != got and want != want)
    if ok and isinstance(want, float): ok = math.copysign(1, got) == math.copysign(1, want) or got != got
    # next to a power of two a shorter float32 may lie on the far side of the interval, where %.*e does not look
    if not ok and op == "reprf32": ok = len(got) < len(want) and struct.unpack("f", struct.pack("f", float(got)))[0] == args[0]
    # Cypra words overflow differently on purpose; only the exception has to match
    if not ok and isinstance(got, Failure) and isinstance(want, Failure) and (want.startswith("OverflowError") or op == "arith"):
        ok = got.split(":")[0] == want.split(":")[0]
    if not ok:
        bad += 1
        if bad <= 20: print(op, ascii(args), "\n   got ", ascii(got), "\n   want", ascii(want))
print("python checked %d cases (%d exceptions): %d wrong" % (seen, errors, bad))
sys.exit(bad > 0)
#CHECKER#
*/

/* The table generator: prints uc_data for runtime/str.c from the Unicode data of the Python that runs it.
   python -c "exec(open('tests/rt/test_str.c', encoding='utf8').read().split('#TABLE' + '#')[1])"
#TABLE#
def ignorable(c):
    f = lambda t: ("A\u03a3" + c + t).lower()[1]
    return f("A") == "\u03c3" and f(" ") == "\u03c2"
def rec(i):
    if 0xD800 <= i < 0xE000: return (0, 0, 0, 0)
    c = chr(i); u, l, t = c.upper(), c.lower(), c.title()
    f = (c.isalpha() | c.isdecimal() << 1 | c.isdigit() << 2 | c.isnumeric() << 3 | c.isspace() << 4 | c.isupper() << 5
         | c.islower() << 6 | (c.istitle() and not c.isupper()) << 7 | c.isprintable() << 8 | ignorable(c) << 9)
    if max(map(len, (u, l, t))) > 1: special.append((i, u, l, t)); return (f | 1 << 10, 0, 0, 0)
    return (f, ord(u) - i, ord(l) - i, ord(t) - i)
special, runs, i, N = [], [], 0, 0x110000
R = [rec(i) for i in range(N)]
UP, LOW = (289, 0, 1, 0), (321, -1, 0, -1); PAIR = "pair"
while i < N:
    j = i
    while j + 1 < N and R[j] == UP and R[j + 1] == LOW: j += 2
    if j > i: runs.append((PAIR, (j - i) // 2)); i = j; continue
    while j < N and R[j] == R[i] and not (R[j] == UP and j + 1 < N and R[j + 1] == LOW): j += 1
    runs.append((R[i], j - i)); i = j
freq = {}
for r, n in runs: freq[r] = freq.get(r, 0) + 1
freq.setdefault(UP, 0); freq.setdefault(LOW, 0)
order = [UP, LOW, PAIR] + sorted((r for r in freq if r not in (UP, LOW, PAIR)), key=lambda r: -freq[r])
out = []
def v(n):
    while True:
        out.append(chr(35 + (n & 31 | (32 if n > 31 else 0))).replace("?", "~").replace("\\", "}")); n >>= 5
        if not n: return
z = lambda n: v(n * 2 if n >= 0 else -n * 2 - 1)
v(len(order))
for r in order:
    if r == PAIR: r = (0, 0, 0, 0)
    v(r[0]); z(r[1]); z(r[2]); z(r[3])
v(len(special)); last = 0
for i, *seqs in special:
    v(i - last); last = i
    for s in seqs:
        v(len(s))
        for c in s: z(ord(c) - i)
v(len(runs))
for r, n in runs: v(order.index(r)); v(n)
s = "".join(out)
print("UC_RECORDS %d, UC_SPECIALS %d, UC_RUNS %d" % (len(order), len(special), len(runs)))
for k in range(0, len(s), 116): print('  "%s"' % s[k:k + 116])
#TABLE#
*/
