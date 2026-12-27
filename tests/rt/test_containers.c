/* Tests and micro benchmark for runtime/list.h, sortkey.h, dict.h and set.h.
     gcc -std=gnu17 -O2 -Wall -Wextra -Wno-unused-parameter -I runtime tests/rt/test_containers.c -o t && ./t && ./t bench
   Stand-alone by default: the runtime functions the headers need are stubs below, on malloc with canaries behind every slot, or
   with -DTC_GUARD on pages that end exactly at the end of the slot. -DTC_WITH_RUNTIME links the real runtime sources instead.
   With -DTC_WITH_RUNTIME -DTC_STRESS, link this file a second time, compiled with -DTC_STRESS_GC, in place of gc.c: a collector
   that runs at every allocation and overwrites what it frees.
   The file includes itself to instantiate the randomised model checks for several types. */
#ifdef TC_STRESS_GC
#include "cypra.h"
#define cy_alloc_slow lazy_alloc_slow
#define cy_grow lazy_grow
void* cy_alloc_slow(size_t size, u32 tid);
void* cy_grow(void* old, size_t keep, size_t size);
#include "../../runtime/gc.c"
#undef cy_alloc_slow
#undef cy_grow

/* The header stays valid: a stale address on the stack can bring a dead object back. */
static void poison(char* p, size_t n) {
  if (p[n - 1] == (char)0xDD && p[8] == (char)0xDD) return;
  memset(p, 0xDD, n);
  *(CyObj*)(void*)p = (CyObj){ CY_T_BYTES, 0 };
}
static void collect_and_poison(void) {
  CyHeap* h = cy_th.heap;
  collect(h);
  for (u32 i = 0; i < h->ready; i++) {
    Block* b = &h->blocks[i];
    if (b->kind == FREE && b->committed && b->dirty) poison(at(h, (u64)i << BLOCK_SHIFT), BLOCK);
    if (b->kind != SMALL) continue;
    for (u32 k = 0; k < b->limit; k++)
      if (!(marks_of(h, i)[k / 64] >> (k % 64) & 1)) poison(at(h, ((u64)i << BLOCK_SHIFT) + (u64)k * b->slot), b->slot);
  }
}
static void* no_cursor(void* p) { /* the next cy_alloc takes the slow path again */
  memset(cy_th.cur, 0, sizeof cy_th.cur);
  memset(cy_th.end, 0, sizeof cy_th.end);
  return p;
}
void* cy_alloc_slow(size_t size, u32 tid) { collect_and_poison(); return no_cursor(lazy_alloc_slow(size, tid)); }
void* cy_grow(void* old, size_t keep, size_t size) { collect_and_poison(); return no_cursor(lazy_grow(old, keep, size)); }

#elif !defined(TC_LIST) && !defined(TC_DICT) && !defined(TC_SET)
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include "cypra.h"

#ifdef TC_STRESS
#define ROUNDS(n) ((n) / 10 + 1)
#else
#define ROUNDS(n) (n)
#endif
static const CyLoc loc = { "test.cyp", "test", 1, 1 };

#define FAIL(...) (fflush(stdout), fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__), fprintf(stderr, __VA_ARGS__), fprintf(stderr, "\n"), exit(1)) /* abort() may open a crash dialog */
#define CHECK(c) do { if (!(c)) FAIL("%s", #c); } while (0)

static u64 rng_state = 1;
static u64 rnd(void) { /* xorshift* */
  u64 x = rng_state;
  x ^= x >> 12; x ^= x << 25; x ^= x >> 27;
  rng_state = x;
  return x * 0x2545F4914F6CDD1Dull;
}
static i64 below(i64 n) { return (i64)((rnd() >> 8) % (u64)n); }
static f64 now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (f64)t.tv_sec + (f64)t.tv_nsec * 1e-9; }

/* ------------------------------------------------------------------ runtime stubs */
#ifndef TC_WITH_RUNTIME

#if defined(TC_GUARD) && defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#elif defined(TC_GUARD)
#include <sys/mman.h>
#endif

typedef struct Block { struct Block* next; size_t slot; void* base; size_t pages; } Block;
static Block* blocks;
static bool light; /* benchmarks: no tracking, a grown buffer is freed at the next growth */
static i64 allocations;
#define CANARY 32

static size_t slot_size(size_t n) { return n <= CY_SMALL_MAX ? cy_class_size(cy_size_class(n)) : (n + 15) & ~(size_t)15; }

static void* block_new(size_t size) {
  size_t slot = slot_size(size), head = 64;
  Block* b;
  allocations++;
#ifdef TC_GUARD
  size_t pages = ((head + slot + 4095) & ~(size_t)4095) + 4096;
#ifdef _WIN32
  char* base = VirtualAlloc(NULL, pages, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  DWORD was;
  if (!base || !VirtualProtect(base + pages - 4096, 4096, PAGE_NOACCESS, &was)) FAIL("no memory");
#else
  char* base = mmap(NULL, pages, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (base == MAP_FAILED || mprotect(base + pages - 4096, 4096, PROT_NONE)) FAIL("no memory");
#endif
  b = (Block*)(base + pages - 4096 - slot - head);
  b->base = base; b->pages = pages;
#else
  b = calloc(1, head + slot + CANARY);
  if (!b) FAIL("no memory");
  memset((char*)b + head + slot, 0xA5, CANARY);
#endif
  b->slot = slot;
  if (!light) { b->next = blocks; blocks = b; }
  return (char*)b + head;
}
static Block* block_of(const void* obj) { return (Block*)((char*)obj - 64); }
static void block_free(Block* b) {
#ifdef TC_GUARD
#ifdef _WIN32
  VirtualFree(b->base, 0, MEM_RELEASE);
#else
  munmap(b->base, b->pages);
#endif
#else
  for (int i = 0; i < CANARY; i++) if (((u8*)b)[64 + b->slot + (size_t)i] != 0xA5) FAIL("write past the end of a slot of %zu bytes", b->slot);
  free(b);
#endif
}
/* Frees everything allocated since the last sweep */
static void sweep(void) {
  while (blocks) { Block* b = blocks; blocks = b->next; block_free(b); }
}

#ifdef cy_th /* see gc.c */
__attribute__((section(".tls$CY"))) CyThread cy_th_tls = { 0 };
#elif defined(CY_MT)
__thread CyThread cy_th;
#else
CyThread cy_th;
#endif
void* cy_alloc_slow(size_t size, u32 tid) {
  if (size > (size_t)1 << 40) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  CyObj* o = block_new(size);
  o->tid = tid;
  return o;
}
size_t cy_usable_size(const void* obj) { return block_of(obj)->slot; }
/* Scratch memory is a block, too: writes behind its end are found when it goes */
void* cy_scratch(size_t bytes) { return block_new(bytes); }
void cy_scratch_end(void* p, size_t bytes) {
  Block* b = block_of(p);
  CHECK(bytes <= b->slot);
  if (light) { block_free(b); return; }
  for (Block** at = &blocks; ; at = &(*at)->next) if (*at == b) { *at = b->next; block_free(b); return; }
}
void* cy_grow(void* old, size_t keep, size_t size) {
  static void* previous;
  size_t slot = cy_usable_size(old);
  CHECK(keep <= slot);
  if (size <= slot) { memset((char*)old + keep, 0, slot - keep); return old; }
  void* p = block_new(size);
  memcpy(p, old, keep);
  if (light) { if (previous) block_free(block_of(previous)); previous = old; }
  return p;
}

static char raised_message[256];
static CyExcKind raised_kind;
#define cy_setjmp(j) __builtin_setjmp((void**)(j))
void cy_raise(CyExcKind kind, const CyLoc* where, const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(raised_message, sizeof raised_message, fmt, ap);
  va_end(ap);
  raised_kind = kind;
  CyHandler* h = cy_th.handlers;
  if (!h) FAIL("uncaught exception: %s", raised_message);
  cy_th.handlers = h->prev;
  __builtin_longjmp((void**)&h->jb, 1);
}
void cy_fail_index(i64 i, i64 len, const CyLoc* where) { cy_raise(CY_E_INDEX, where, "index %lld, length %lld", (long long)i, (long long)len); }
#undef CY_FAIL_INDEX
#undef CY_FAIL_ZERO
#define CY_FAIL_INDEX(N, TEXT) void cy_fail_index_##N(i64 i, i64 len, const CyLoc* where) { (void)i; (void)len; cy_raise(CY_E_INDEX, where, TEXT); }
#define CY_FAIL_ZERO(N, TEXT) void cy_fail_zero_##N(const CyLoc* where) { cy_raise(CY_E_ZERODIV, where, TEXT); }
CY_FAILS(CY_FAIL_INDEX, CY_FAIL_ZERO)
static bool raised(CyHandler* h, CyExcKind kind, const char* message) {
  return raised_kind == kind && (!message || strcmp(raised_message, message) == 0);
}

i64 cy_slice(i64 len, i64 lo, i64 hi, i64 step, int has, i64* start, const CyLoc* where) {
  if (step == 0) cy_raise(CY_E_VALUE, where, "slice step cannot be zero");
  i64 least = step > 0 ? 0 : -1, most = step > 0 ? len : len - 1;
  if (!(has & 1)) lo = step > 0 ? least : most; else { if (lo < 0) lo += len; lo = lo < least ? least : lo > most ? most : lo; }
  if (!(has & 2)) hi = step > 0 ? most : least; else { if (hi < 0) hi += len; hi = hi < least ? least : hi > most ? most : hi; }
  *start = lo;
  if (step > 0) return hi > lo ? (hi - lo - 1) / step + 1 : 0;
  return lo > hi ? (i64)(((u64)(lo - hi) - 1) / (0 - (u64)step)) + 1 : 0;
}
void cy_sb_reserve(CySB* sb, i64 extra) {
  char* p = cy_alloc(8 + (size_t)(sb->len + extra) * 2, CY_T_BYTES);
  memcpy(p + 8, sb->p, (size_t)sb->len);
  sb->p = p + 8; sb->cap = (sb->len + extra) * 2;
}
void cy_sb_i64(CySB* sb, i64 v) { char t[32]; cy_sb_lit(sb, t, snprintf(t, sizeof t, "%lld", (long long)v)); }
CY_FUNC_FN(void, cy_sb_repr, CY_V(CySB*, sb), CY_S(s)) { cy_sb_lit(sb, "'", 1); cy_sb_str(sb, s); cy_sb_lit(sb, "'", 1); }
u64 cy_text_seed[2] = { 0x9E3779B97F4A7C15ull, 0xA24BAED4963EE407ull };
CY_FUNC_FN(u64, cy_str_hash_long, CY_S(s)) {
  u64 h = 7;
  for (i64 i = 0; i < cy_s_size(s); i++) h = cy_mix(h ^ (u8)CY_S_PTR(s)[i]);
  return h;
}
CY_TEXT_FN(cy_str_keep_view, CY_S(s)) { return s; } /* no key here is a view */
CY_FUNC_FN(bool, cy_str_same, CY_S(a), CY_S(b)) { return memcmp(CY_S_PTR(a), CY_S_PTR(b), (size_t)cy_s_size(a)) == 0; }
CY_FUNC_FN(int, cy_str_cmp, CY_S(a), CY_S(b)) {
  i64 n = cy_s_size(a), m = cy_s_size(b);
  int c = memcmp(CY_S_DATA(a), CY_S_DATA(b), (size_t)(n < m ? n : m));
  return c ? c : (n > m) - (n < m);
}

#else
#pragma GCC diagnostic ignored "-Wclobbered" /* the variables these name are set before cy_setjmp and do not change after it */
#pragma GCC diagnostic ignored "-Wuninitialized"
static bool light;
static void sweep(void) { cy_gc_collect(); }
static bool raised(CyHandler* h, CyExcKind kind, const char* message) {
  return cy_isinstance(h->exc, cy_exc_tid[kind]) &&
         (!message || ((i64)strlen(message) == cy_s_size(h->exc->message) && memcmp(message, CY_S_DATA(h->exc->message), strlen(message)) == 0));
}
#endif

/* Runs a statement that must raise */
#define RAISES(kind, message, ...) do { \
    CyHandler h_; \
    if (CY_TRY(h_)) { __VA_ARGS__; CY_POP(h_); FAIL("no exception from %s", #__VA_ARGS__); } \
    else if (!raised(&h_, kind, message)) FAIL("wrong exception from %s", #__VA_ARGS__); \
  } while (0)

/* User code inside comparisons: when `bomb` counts down to 0 it throws, or calls `sabotage` if set. */
static i64 bomb = -1, calls;
static void (*sabotage)(void);
static __attribute__((noinline)) void user_code(void) {
  calls++;
  if (bomb < 0 || bomb-- > 0) return;
  if (sabotage) { void (*f)(void) = sabotage; sabotage = NULL; f(); return; }
  cy_raise(CY_E_RUNTIME, NULL, "bomb");
}

/* ------------------------------------------------------------------ element types */

typedef bool Bool; /* `bool` is a macro, which breaks token pasting */
typedef struct Rec { i64 key; f64 tag; CyS s; } Rec; /* ordered by key only: tag reveals stability */
typedef struct Big { i32 key; i32 pad[199]; } Big;

#define POOL 512
static CyS pool[POOL]; /* short and long texts, two equal ones next to each other; long ones lie at different places */
static char pool_text[POOL][24];

static i64 make_i64(void) { return below(4) ? below(40) - 20 : (i64)rnd(); }
static f64 make_f64(void) { static const f64 v[] = { 0.0, -0.0, 1.5, -1.5, 1e300, -1e300, INFINITY, -INFINITY, 5e-324 }; return below(2) ? v[below(9)] : (f64)(i64)rnd() / 1e15; }
static f32 make_f32(void) { static const f32 v[] = { 0.0f, -0.0f, 1.5f, -1.5f, INFINITY, -INFINITY, 1e-45f }; return below(2) ? v[below(7)] : (f32)(i64)rnd(); }
static u8 make_u8(void) { return (u8)(below(2) ? below(256) : below(5)); }
static i8 make_i8(void) { return (i8)rnd(); }
static u16 make_u16(void) { return (u16)rnd(); }
static i16 make_i16(void) { return (i16)rnd(); }
static u32 make_u32(void) { return below(2) ? (u32)rnd() : (u32)below(9); }
static i32 make_i32(void) { return below(2) ? (i32)rnd() : (i32)below(9) - 4; }
static u64 make_u64(void) { return below(2) ? rnd() : (u64)below(9); }
static bool make_bool(void) { return below(2); }
static CyS make_str(void) { return pool[below(POOL)]; }
static bool same_words(CyS a, CyS b) { return a.a == b.a && a.b == b.b; }
static Rec make_rec(void) { return (Rec){ below(30), (f64)below(1 << 20), pool[below(POOL)] }; }
static Big make_big(void) { Big b = { 0 }; b.key = (i32)below(30); b.pad[198] = (i32)rnd(); return b; }

static bool str_less(CyS a, CyS b) {
  user_code();
  i64 na = cy_s_size(a), nb = cy_s_size(b), n = na < nb ? na : nb;
  int c = memcmp(CY_S_DATA(a), CY_S_DATA(b), (size_t)n);
  return c ? c < 0 : na < nb;
}
static bool rec_eq(Rec a, Rec b) { user_code(); return a.key == b.key && a.tag == b.tag && same_words(a.s, b.s); }
static bool chaos; /* makes rec_less contradict itself */
static bool rec_less(Rec a, Rec b) { user_code(); return chaos ? below(2) : a.key < b.key; }
static bool str_same(CyS a, CyS b) { user_code(); return cy_str_eq(a, b); }
static bool big_less(Big a, Big b) { user_code(); return a.key < b.key; }
/* An enum without payload is an i32, and its operators may treat the values in any way */
typedef i32 Enum;
static bool enum_same(Enum a, Enum b) { user_code(); return a % 4 == b % 4; }
static bool enum_less(Enum a, Enum b) { user_code(); return ((u32)a * 7) % 32 < ((u32)b * 7) % 32; }

/* Everything the GC needs to know, also for the stand-alone mode where nobody looks at it */
enum { T_EXC = CY_T_USER, T_LISTS, T_BUF_REC, T_PAIR_REC, T_PAIR_SREC, T_PAIR_STR, T_DICT, T_SET, T_ENT_II, T_ENT_SR, T_ENT_RS, T_ENT_S, T_PAIR_SS, T_ENT_SS, T_COUNT };

/* ------------------------------------------------------------------ list instances */

#define PLAIN_EQ(a, b) ((a) == (b))
#define PLAIN_LT(a, b) ((a) < (b))

#define SCALARS(X) X(i64) X(f64) X(u8) X(i8) X(u16) X(i16) X(u32) X(i32) X(u64) X(f32) X(Bool)
#define SCALAR_LIST(X) typedef struct List_##X { CY_LIST_FIELDS(X) } List_##X;
SCALARS(SCALAR_LIST)
typedef struct List_str { CY_LIST_FIELDS(CyS) } List_str;
typedef struct List_Rec { CY_LIST_FIELDS(Rec) } List_Rec;
typedef struct List_Big { CY_LIST_FIELDS(Big) } List_Big;
typedef struct List_Enum { CY_LIST_FIELDS(Enum) } List_Enum;

#define TC_LIST i64
#include "test_containers.c"
#define TC_LIST f64
#include "test_containers.c"
#define TC_LIST u8
#include "test_containers.c"
#define TC_LIST i8
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST u16
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST i16
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST u32
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST i32
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST u64
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST f32
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST Bool
#define TC_SORT_ONLY
#include "test_containers.c"
#define TC_LIST str
#define TC_T CyS
#define TC_EQ(a, b) str_same(a, b)
#define TC_LT(a, b) str_less(a, b)
#define TC_BUF CY_T_BUF_STR
#include "test_containers.c"
#define TC_LIST Rec
#define TC_T Rec
#define TC_EQ(a, b) rec_eq(a, b)
#define TC_LT(a, b) rec_less(a, b)
#define TC_BUF T_BUF_REC
#include "test_containers.c"
#define TC_LIST Big
#define TC_T Big
#define TC_LT(a, b) big_less(a, b)
#define TC_BUF CY_T_BYTES
#include "test_containers.c"
#define TC_LIST Enum
#define TC_T Enum
#define TC_EQ(a, b) enum_same(a, b)
#define TC_LT(a, b) enum_less(a, b)
#define TC_BUF CY_T_BYTES
#define TC_SORT_ONLY
#include "test_containers.c"

/* sort by key: scalar keys take the radix path, string keys may run user code */
#define S by_i64
#define T Rec
#define K i64
#define K_LT PLAIN_LT
#define SK_HASPTR 1
#define SK_TID T_PAIR_REC
#include "sortkey.h"
#define S by_f32
#define T CyS
#define K f32
#define K_LT PLAIN_LT
#define SK_HASPTR 1
#define SK_TID T_PAIR_STR
#include "sortkey.h"
#define S by_str
#define T Rec
#define K CyS
#define K_LT(a, b) str_less(a, b)
#define SK_HASPTR 1
#define SK_TID T_PAIR_SREC
#include "sortkey.h"

#define S by_enum
#define T Rec
#define K Enum
#define K_LT enum_less
#define SK_HASPTR 1
#define SK_TID T_PAIR_REC
#include "sortkey.h"

static void test_sort_key(void) {
  for (int round = 0; round < ROUNDS(600); round++) {
    i64 n = round < 60 ? round : below(round % 50 == 0 ? 20000 : 700);
    bool reverse = below(2);
    size_t un = (size_t)n + 1;
    Rec* data = malloc(un * sizeof(Rec)); Rec* was = malloc(un * sizeof(Rec));
    CyS* ptrs = malloc(un * sizeof(CyS)); CyS* ptrs_was = malloc(un * sizeof(CyS));
    i64* k1 = malloc(un * sizeof(i64)); f32* k2 = malloc(un * sizeof(f32)); CyS* k3 = malloc(un * sizeof(CyS)); Enum* k4 = malloc(un * sizeof(Enum));
    i64 range = below(2) ? 8 : 1ll << 50;
    for (i64 i = 0; i < n; i++) {
      k1[i] = below(range) - range / 2; k2[i] = (f32)k1[i]; k3[i] = pool[below(POOL)]; k4[i] = (Enum)below(32);
      data[i] = (Rec){ i, (f64)k1[i], k3[i] };
      ptrs[i] = pool[i % POOL];
    }
    memcpy(was, data, (size_t)n * sizeof(Rec)); memcpy(ptrs_was, ptrs, (size_t)n * sizeof(CyS));
    by_i64_sort(data, k1, n, reverse);
    for (i64 i = 1; i < n; i++) { /* Rec.key is the original position */
      f64 a = data[i - 1].tag, b = data[i].tag;
      CHECK(a == b ? data[i - 1].key < data[i].key : (a < b) != reverse);
    }
    for (i64 i = 0; i < n; i++) CHECK(memcmp(&data[i], &was[data[i].key], sizeof(Rec)) == 0);
    memcpy(data, was, (size_t)n * sizeof(Rec));
    by_str_sort(data, k3, n, reverse);
    for (i64 i = 1; i < n; i++) {
      bool lt = str_less(data[i - 1].s, data[i].s), gt = str_less(data[i].s, data[i - 1].s);
      CHECK(!lt && !gt ? data[i - 1].key < data[i].key : lt != reverse);
    }
    memcpy(data, was, (size_t)n * sizeof(Rec));
    by_enum_sort(data, k4, n, reverse);
    for (i64 i = 1; i < n; i++) {
      Enum a = k4[data[i - 1].key], b = k4[data[i].key];
      CHECK(a == b ? data[i - 1].key < data[i].key : enum_less(a, b) != reverse);
    }
    by_f32_sort(ptrs, k2, n, reverse);
    i64 check = 0, expect = 0;
    for (i64 i = 0; i < n; i++) { check += (i64)(ptrs[i].a >> 1); expect += (i64)(ptrs_was[i].a >> 1); }
    CHECK(check == expect);
    if (n > 1) { /* a key comparison that throws leaves data alone */
      memcpy(data, was, (size_t)n * sizeof(Rec));
      bomb = below(n - 1);
      RAISES(CY_E_RUNTIME, "bomb", by_str_sort(data, k3, n, reverse));
      bomb = -1;
      CHECK(memcmp(data, was, (size_t)n * sizeof(Rec)) == 0);
    }
    free(data); free(was); free(ptrs); free(ptrs_was); free(k1); free(k2); free(k3); free(k4);
    sweep();
  }
}

/* ------------------------------------------------------------------ list: code that interferes */

static List_Rec* victim;
static void grow_victim(void) { for (int i = 0; i < 1000; i++) List_Rec_push(victim, make_rec()); }
static void drop_victim(void) { List_Rec_clear(victim); }
static void swap_victim(void) { Rec r = List_Rec_pop(victim, &loc); List_Rec_reserve(victim, CY_CAP(victim) * 3); List_Rec_push(victim, r); }

static void test_list_interference(void) {
  void (*const how[])(void) = { grow_victim, drop_victim, swap_victim };
  for (int round = 0; round < ROUNDS(3000); round++) {
    i64 n = 2 + below(300);
    List_Rec* l = List_Rec_new(0);
    for (i64 i = 0; i < n; i++) List_Rec_push(l, make_rec());
    List_Rec* c = List_Rec_copy(l);
    bool reverse = below(2);
    bomb = below(n - 1);
    RAISES(CY_E_RUNTIME, "bomb", List_Rec_sort(l, reverse));
    CHECK(CY_LEN(l) == n && memcmp(l->data, c->data, (size_t)n * sizeof(Rec)) == 0);
    victim = l;
    int h = (int)below(3);
    bomb = below(n - 1); sabotage = how[h];
    if (h == 2) { List_Rec_sort(l, reverse); CHECK(CY_LEN(l) == n); for (i64 i = 1; i < n; i++) CHECK(!(reverse ? l->data[i - 1].key < l->data[i].key : l->data[i].key < l->data[i - 1].key)); }
    else { RAISES(CY_E_VALUE, "list modified during sort", List_Rec_sort(l, reverse)); check_List_Rec(l); }
    victim = l = List_Rec_copy(c);
    Rec absent = { -1, 0, CY_S_NONE };
    bomb = below(n); sabotage = how[below(3)];
    CHECK(List_Rec_find(l, absent, 0) == -1);
    victim = l = List_Rec_copy(c);
    bomb = below(n); sabotage = how[below(3)];
    CHECK(List_Rec_count(l, absent) == 0);
    victim = l = List_Rec_copy(c);
    bomb = below(n); sabotage = how[below(3)];
    List_Rec_eq(l, c);
    victim = l = List_Rec_copy(c);
    i64 at = List_Rec_find(l, c->data[n - 1], 0);
    bomb = at; sabotage = drop_victim; /* the list is emptied by the comparison that finds the element */
    List_Rec_remove(l, c->data[n - 1], &loc);
    CHECK(CY_LEN(l) == 0);
    check_List_Rec(l);
    bomb = -1; sabotage = NULL;
    /* a comparison that makes no sense gives some permutation */
    l = List_Rec_new(0);
    f64 sum = 0;
    for (i64 i = 0; i < n; i++) { List_Rec_push(l, (Rec){ i, (f64)(i * i), CY_S_NONE }); sum += (f64)(i * i); }
    chaos = true; List_Rec_sort(l, reverse); chaos = false;
    for (i64 i = 0; i < n; i++) { sum -= l->data[i].tag; CHECK(l->data[i].tag == (f64)(l->data[i].key * l->data[i].key)); }
    CHECK(sum == 0);
    sweep();
  }
}

static void test_list_edges(void) {
  RAISES(CY_E_MEMORY, NULL, List_i64_filled(1, INT64_MAX, &loc));
  RAISES(CY_E_MEMORY, NULL, List_i64_filled(0, 1ll << 60, &loc));
  RAISES(CY_E_MEMORY, NULL, List_i64_new(1ll << 62));
  List_i64* l = List_i64_filled(3, 10, &loc);
  RAISES(CY_E_MEMORY, NULL, List_i64_repeat(l, INT64_MAX, &loc));
  RAISES(CY_E_MEMORY, NULL, List_i64_repeat(l, INT64_MAX / 10, &loc));
  RAISES(CY_E_MEMORY, NULL, List_i64_reserve(l, INT64_MAX));
  RAISES(CY_E_VALUE, NULL, List_i64_slice(l, 0, 5, 0, 3, &loc));
  RAISES(CY_E_INDEX, "pop from empty list", List_i64_pop(List_i64_new(0), &loc));
  RAISES(CY_E_INDEX, "pop from empty list", List_i64_pop_at(List_i64_new(0), 0, &loc));
  RAISES(CY_E_VALUE, "list.remove(x): x not in list", List_i64_remove(l, 4, &loc));
  RAISES(CY_E_VALUE, "attempt to assign sequence of size 10 to extended slice of size 5", List_i64_set_slice(l, 0, 0, 2, 0, l, &loc));
  CHECK(CY_LEN(l) == 10 && l->data[9] == 3);
  CHECK(CY_LEN(List_i64_filled(1, -5, &loc)) == 0 && CY_LEN(List_i64_repeat(l, -5, &loc)) == 0);
  CHECK(CY_LEN(List_i64_slice(l, INT64_MIN, INT64_MAX, INT64_MAX, 3, &loc)) == 1);
  CHECK(CY_LEN(List_i64_slice(l, INT64_MAX, INT64_MIN, INT64_MIN, 3, &loc)) == 1);
  List_i64_del_slice(l, INT64_MAX, INT64_MIN, INT64_MIN, 3, &loc);
  CHECK(CY_LEN(l) == 9);
  /* the capacity uses the whole slot, an empty list has no buffer */
  CHECK(List_i64_new(0)->data == NULL && CY_CAP(List_i64_new(0)) == 0);
  CHECK(CY_CAP(List_i64_new(4)) == 4 && CY_CAP(List_i64_new(16)) == 17 && CY_CAP(List_u8_new(1)) == 8); /* slots of 40, 144 and 16 bytes */
  { /* == on floats is not a comparison of bytes */
    List_f64* f = List_f64_filled(0.0, 40, &loc); List_f64* g = List_f64_filled(-0.0, 40, &loc);
    CHECK(List_f64_eq(f, g) && List_f64_find(f, -0.0, 7) == 7 && List_f64_count(g, 0.0) == 40);
    f->data[33] = NAN;
    CHECK(List_f64_find(f, NAN, 0) == -1 && List_f64_count(f, NAN) == 0 && !List_f64_eq(f, List_f64_copy(f)) && List_f64_eq(f, f));
    CHECK(List_f64_find(f, 0.0, 33) == 34 && List_f64_find(List_f64_new(0), 0.0, 0) == -1 && List_f64_find(f, 0.0, INT64_MAX) == -1);
    CHECK(List_f64_find(f, 0.0, INT64_MIN) == 0 && List_i64_eq(List_i64_new(0), List_i64_new(9)));
  }
  /* NaN: some order, nothing lost */
  for (int round = 0; round < 200; round++) {
    i64 n = below(ROUNDS(1000)), nans = 0; u64 sum = 0, after = 0;
    List_f64* f = List_f64_new(0);
    for (i64 i = 0; i < n; i++) List_f64_push(f, below(5) ? make_f64() : NAN);
    for (i64 i = 0; i < n; i++) { u64 b; memcpy(&b, &f->data[i], 8); sum += b * 31; nans += isnan(f->data[i]) != 0; }
    List_f64_sort(f, below(2));
    for (i64 i = 0; i < n; i++) { u64 b; memcpy(&b, &f->data[i], 8); after += b * 31; nans -= isnan(f->data[i]) != 0; }
    CHECK(sum == after && nans == 0);
  }
  sweep();
}

/* Comparisons: about n log2 n for random input, linear for sorted and reversed input and for a few appended elements */
static void test_sort_cost(void) {
  i64 n = 100000;
  for (int shape = 0; shape < 4; shape++) {
    List_Rec* l = List_Rec_new(n);
    for (i64 i = 0; i < n; i++) List_Rec_push(l, (Rec){ shape == 0 ? i : shape == 1 ? -i : shape == 2 && i < n - 10 ? i : below(n), (f64)i, CY_S_NONE });
    for (int reverse = 0; reverse < 2; reverse++) {
      calls = 0;
      List_Rec_sort(l, reverse);
      if (reverse == 0) CHECK(calls < (shape < 2 ? n + 2 : shape == 2 ? 5 * n / 2 : 20 * n));
      else CHECK(shape == 3 || calls < 5 * n / 2);
    }
  }
  sweep();
}

/* ------------------------------------------------------------------ dict and set instances */

static u64 bad_hash; /* and-mask that makes hashes collide */
static u64 hash_i64(i64 v) { user_code(); return cy_hash_i64(v) & bad_hash; }
static bool eq_i64(i64 a, i64 b) { user_code(); return a == b; }
static u64 hash_str(CyS s) { user_code(); return cy_str_hash(s) & bad_hash; }
static u64 hash_rec(Rec r) { user_code(); return cy_hash_combine(cy_hash_i64(r.key), cy_hash_f64(r.tag)) & bad_hash; }
static bool eq_rec(Rec a, Rec b) { user_code(); return a.key == b.key && a.tag == b.tag; }
static i64 key_i64(i64 i) { return i * 1000003 - 77; }
static CyS key_str(i64 i) { return pool[i * 2 + below(2)]; } /* either of two equal strings */
static Rec key_rec(i64 i) { return (Rec){ i, -0.5, pool[below(POOL)] }; }

typedef struct Ent_ii CY_DICT_ENTRY(i64, i64) Ent_ii;
typedef struct Dict_ii { CY_DICT_FIELDS(Ent_ii) } Dict_ii;
typedef struct Ent_sr CY_DICT_ENTRY(CyS, Rec) Ent_sr;
typedef struct Dict_sr { CY_DICT_FIELDS(Ent_sr) } Dict_sr;
typedef struct Ent_rs CY_DICT_ENTRY(Rec, CyS) Ent_rs;
typedef struct Dict_rs { CY_DICT_FIELDS(Ent_rs) } Dict_rs;
typedef struct Ent_i CY_SET_ENTRY(i64) Ent_i;
typedef struct Set_i { CY_DICT_FIELDS(Ent_i) } Set_i;
typedef struct Ent_s CY_SET_ENTRY(CyS) Ent_s;
typedef struct Set_s { CY_DICT_FIELDS(Ent_s) } Set_s;

#define TC_DICT Dict_ii
#define TC_ENT Ent_ii
#define TC_K i64
#define TC_V i64
#define TC_ENT_TID T_ENT_II
#define TC_KEY key_i64
#define TC_HASH hash_i64
#define TC_KEQ eq_i64
#define TC_REPR(sb, k) cy_sb_i64(sb, k)
#define TC_VAL make_i64
#define TC_VEQ PLAIN_EQ
#include "test_containers.c"
#define TC_DICT Dict_sr
#define TC_ENT Ent_sr
#define TC_K CyS
#define TC_V Rec
#define TC_ENT_TID T_ENT_SR
#define TC_KEY key_str
#define TC_HASH hash_str
#define TC_KEQ str_same
#define TC_QUICK same_words /* textkey.h */
#define TC_REPR(sb, k) cy_sb_repr(sb, k)
#define TC_VAL make_rec
#define TC_VEQ rec_eq
#include "test_containers.c"
#define TC_DICT Dict_rs
#define TC_ENT Ent_rs
#define TC_K Rec
#define TC_V CyS
#define TC_ENT_TID T_ENT_RS
#define TC_KEY key_rec
#define TC_HASH hash_rec
#define TC_KEQ eq_rec
#define TC_REPR(sb, k) cy_sb_i64(sb, (k).key)
#define TC_VAL make_str
#define TC_VEQ same_words
#include "test_containers.c"

#define TC_SET Set_i
#define TC_ENT Ent_i
#define TC_K i64
#define TC_ENT_TID CY_T_BYTES
#define TC_KEY key_i64
#define TC_HASH hash_i64
#define TC_KEQ eq_i64
#define TC_REPR(sb, k) cy_sb_i64(sb, k)
#include "test_containers.c"
#define TC_SET Set_s
#define TC_ENT Ent_s
#define TC_K CyS
#define TC_ENT_TID T_ENT_S
#define TC_KEY key_str
#define TC_HASH hash_str
#define TC_KEQ str_same
#define TC_QUICK same_words /* textkey.h */
#define TC_REPR(sb, k) cy_sb_repr(sb, k)
#include "test_containers.c"

static void test_dict_edges(void) {
  bad_hash = ~0ull;
  Dict_ii* d = Dict_ii_new(0);
  CHECK(!d->ents && !d->index && d->mask == 0 && d->cap == 0 && !Dict_ii_find(d, 1) && !Dict_ii_del(d, 1) && Dict_ii_next(d, 0) == -1);
  RAISES(CY_E_KEY, "42", Dict_ii_get(d, 42, &loc));
  RAISES(CY_E_KEY, "42", Dict_ii_pop(d, 42, &loc));
  RAISES(CY_E_KEY, "'k000'", Dict_sr_get(Dict_sr_new(3), pool[0], &loc));
  RAISES(CY_E_KEY, "'pop from an empty set'", Set_i_pop(Set_i_new(0), &loc));
  RAISES(CY_E_KEY, "7", Set_i_remove(Set_i_new(0), 7, &loc));
  RAISES(CY_E_MEMORY, NULL, Dict_ii_new((1ll << 31) + 1));
  /* a queue and a stack stay small and fast */
  for (i64 i = 0; i < 300000; i++) { Dict_ii_set(d, i, i); if (i >= 100) CHECK(Dict_ii_del(d, i - 100)); }
  CHECK(d->count == 100 && d->mask < 512);
  check_Dict_ii(d);
  for (i64 i = 0; i < 200000; i++) Dict_ii_set(d, -i, i);
  Ent_ii e = { 0 };
  for (i64 n = d->count; n > 0; n--) CHECK(d->count == n && Dict_ii_popitem(d, &e));
  CHECK(!Dict_ii_popitem(d, &e) && d->used == 0);
  /* reserving avoids later growth, shrinking gives memory back */
  d = Dict_ii_new(1000);
  Ent_ii* ents = d->ents;
  for (i64 i = 0; i < 1000; i++) Dict_ii_set(d, i, i);
  CHECK(d->ents == ents);
  for (i64 i = 0; i < 990; i++) Dict_ii_del(d, i);
  for (i64 i = 0; i < 1000; i++) { Dict_ii_set(d, -1 - i, 0); Dict_ii_del(d, -1 - i); }
  check_Dict_ii(d);
  /* loops over large tables fetch ahead, up to the last entry */
  const i64 n = 100000;
  Set_i *a = Set_i_new(0), *b = Set_i_new(0);
  Dict_ii *p = Dict_ii_new(0), *q = Dict_ii_new(0);
  for (i64 i = 0; i < n; i++) { Set_i_add(a, i * 2); Set_i_add(b, i * 3); Dict_ii_set(p, i * 2, i); Dict_ii_set(q, i * 3, i); }
  for (i64 i = 0; i < n; i += 7) { Set_i_del(a, i * 2); Dict_ii_del(p, i * 2); }
  const i64 left = n - (n + 6) / 7, both = (n + 2) / 3 - (n + 20) / 21;
  CHECK(a->count == left && Set_i_inter(a, b)->count == both && Set_i_inter(b, a)->count == both && Set_i_diff(a, b)->count == left - both);
  CHECK(Set_i_union(a, b)->count == left + n - both && Set_i_symdiff(a, b)->count == left + n - 2 * both && !Set_i_subset(a, b) && Set_i_subset(a, Set_i_union(b, a)));
  Dict_ii* r = Dict_ii_copy(p);
  CHECK(Dict_ii_eq(r, p) && !Dict_ii_eq(p, q));
  Dict_ii_update(r, q);
  CHECK(r->count == left + n - both && *Dict_ii_find(r, 6) == 2 && *Dict_ii_find(r, 4) == 2 && !Dict_ii_eq(r, p));
  check_Dict_ii(r);
  sweep();
}

/* ------------------------------------------------------------------ garbage collection */
#ifdef TC_WITH_RUNTIME

/* Elements that only the container (or a sort in progress) keeps alive, and user code that allocates and collects */
static void churn(void) {
  static i64 tick;
  cy_str_new("garbage garbage garbage garbage", 31);
  if (++tick % 97 == 0) cy_gc_collect();
}
static CyListStr* gc_victims[2]; /* when gc_fuse counts down to 0, a comparison empties these */
static i64 gc_fuse = -1;
enum { GC_LEN = 19 };
static bool gc_less(CyS a, CyS b) {
  churn();
  CHECK(cy_s_size(a) == GC_LEN && cy_s_size(b) == GC_LEN && CY_S_PTR(a)[0] == 't' && CY_S_PTR(b)[0] == 't');
  if (gc_fuse >= 0 && gc_fuse-- == 0) for (int i = 0; i < 2; i++) if (gc_victims[i]) memset(gc_victims[i]->data, 0, (size_t)CY_LEN(gc_victims[i]) * sizeof(CyS));
  return cy_str_cmp(a, b) < 0;
}
static bool gc_same(CyS a, CyS b) { churn(); return cy_str_eq(a, b); }
static u64 gc_hash(CyS s) { churn(); return cy_str_hash(s) & bad_hash; }
static CyS gc_make(i64 i) { char t[32]; return cy_str_new(t, snprintf(t, sizeof t, "text %08lld, long", (long long)i)); }
static i64 gc_number(CyS s) {
  char t[32] = { 0 };
  CHECK(cy_s_size(s) == GC_LEN);
  memcpy(t, CY_S_PTR(s), 13);
  CHECK(memcmp(t, "text ", 5) == 0);
  return atoll(t + 5);
}
#define L CyListStr
#define T CyS
#define L_TID CY_T_LIST_STR
#define B_TID CY_T_BUF_STR
#define L_HASPTR 1
#define L_EQ gc_same
#define L_LT gc_less
#include "list.h"
#define S gc_by_str
#define T CyS
#define K CyS
#define K_LT gc_less
#define SK_HASPTR 1
#define SK_TID T_PAIR_SS
#include "sortkey.h"
#define S gc_by_int
#define T CyS
#define K i64
#define K_LT PLAIN_LT
#define SK_HASPTR 1
#define SK_TID T_PAIR_STR
#include "sortkey.h"
typedef struct Ent_ss CY_DICT_ENTRY(CyS, CyS) Ent_ss;
typedef struct Dict_ss { CY_DICT_FIELDS(Ent_ss) } Dict_ss;
#define D Dict_ss
#define E Ent_ss
#define K CyS
#define V CyS
#define D_TID T_DICT
#define E_TID T_ENT_SS
#define K_HASH gc_hash
#define K_EQ gc_same
#define K_REPR(sb, k) cy_sb_repr(sb, k)
#define V_EQ gc_same
#include "dict.h"
typedef struct Ent_g CY_SET_ENTRY(CyS) Ent_g;
typedef struct Set_g { CY_DICT_FIELDS(Ent_g) } Set_g;
#define S Set_g
#define E Ent_g
#define K CyS
#define S_TID T_SET
#define E_TID T_ENT_S
#define K_HASH gc_hash
#define K_EQ gc_same
#define K_REPR(sb, k) cy_sb_repr(sb, k)
#include "set.h"

/* Only the buffers of the sort keep the elements alive once the lists are empty */
static __attribute__((noinline)) void gc_sort_alone(i64 n, bool reverse, bool by_key) {
  CyListStr* l = CyListStr_new(0);
  CyListStr* k = CyListStr_new(0);
  for (i64 i = 0; i < n; i++) { i64 x = below(1000); CyListStr_push(l, gc_make(x)); CyListStr_push(k, gc_make(x)); }
  gc_victims[0] = l; gc_victims[1] = k; gc_fuse = below(n);
  if (by_key) gc_by_str_sort(l->data, k->data, n, reverse); else CyListStr_sort(l, reverse);
  gc_fuse = -1; gc_victims[0] = gc_victims[1] = NULL;
  for (i64 i = 1; i < n; i++) CHECK((reverse ? -1 : 1) * (gc_number(l->data[i]) - gc_number(l->data[i - 1])) >= 0);
}

static void test_gc(void) {
  enum { IDS = 400 };
  static i64 last[IDS];
  bad_hash = ~0ull;
  for (int round = 0; round < ROUNDS(60); round++) {
    i64 n = 1 + below(round % 3 ? 40 : ROUNDS(3000));
    bool reverse = round & 1;
    for (int i = 0; i < 8; i++) gc_sort_alone(2 + below(i < 6 ? 60 : ROUNDS(2500)), reverse, i & 1);
    CyListStr* l = CyListStr_new(0);
    CyListStr* half = CyListStr_new(0);
    for (i64 i = 0; i < n; i++) CyListStr_push(l, gc_make(below(1000)));
    CyListStr* c = CyListStr_copy(l);
    CyListStr_sort(l, reverse);
    for (i64 i = 1; i < n; i++) CHECK((reverse ? -1 : 1) * (gc_number(l->data[i]) - gc_number(l->data[i - 1])) >= 0);
    CyListStr* v = CyListStr_copy(c);
    gc_by_str_sort(v->data, c->data, n, reverse);
    List_i64* k = List_i64_new(0);
    for (i64 i = 0; i < n; i++) List_i64_push(k, gc_number(c->data[i]));
    CyListStr* w = CyListStr_copy(c);
    gc_by_int_sort(w->data, k->data, n, reverse);
    for (i64 i = 0; i < n; i++) CHECK(same_words(v->data[i], w->data[i]) && gc_number(v->data[i]) == gc_number(l->data[i]));
    CHECK(CyListStr_find(l, gc_make(gc_number(l->data[n - 1])), 0) >= 0);
    for (int i = 0; i < 8; i++) {
      i64 lo = below(n + 1), hi = below(n + 1);
      half = i & 1 ? CyListStr_concat(CyListStr_slice(c, lo, hi, 1, 3, &loc), half) : CyListStr_slice(CyListStr_repeat(half, 2, &loc), 0, 3000, 1 + i / 4, 2, &loc);
      CyListStr_set_slice(half, lo, hi, 1, 3, i & 2 ? half : c, &loc);
      CyListStr_insert(half, lo, gc_make(lo));
    }
    for (i64 i = 0; i < CY_LEN(half); i++) gc_number(half->data[i]);

    Dict_ss* d = Dict_ss_new(0);
    Set_g* s = Set_g_new(0);
    for (i64 i = 0; i < IDS; i++) last[i] = -1;
    for (i64 i = 0; i < n * 2; i++) {
      i64 id = below(IDS);
      if (below(3) == 0) {
        CHECK(Dict_ss_del(d, gc_make(id)) == (last[id] >= 0));
        CHECK(Set_g_del(s, gc_make(id)) == (last[id] >= 0));
        last[id] = -1;
      } else {
        Dict_ss_set(d, gc_make(id), gc_make(i));
        CHECK(Set_g_add(s, gc_make(id)) == (last[id] < 0));
        last[id] = i;
      }
      if (i % 200 == 0) { Dict_ss* e = d; d = Dict_ss_copy(d); if (i % 400) Dict_ss_update(d, e); else CHECK(Dict_ss_eq(d, e)); s = Set_g_union(Set_g_inter(s, Set_g_copy(s)), Set_g_symdiff(s, s)); }
    }
    for (i64 id = 0; id < IDS; id++) {
      CyS* p = Dict_ss_find(d, gc_make(id));
      CHECK((p != NULL) == (last[id] >= 0) && Set_g_has(s, gc_make(id)) == (p != NULL));
      if ((p = Dict_ss_find(d, gc_make(id)))) CHECK(gc_number(*p) == last[id]);
    }
    if (d->count) { Ent_ss e; Dict_ss_popitem(d, &e); churn(); CHECK(last[gc_number(e.key)] == gc_number(e.val)); }
  }
}
#endif

/* ------------------------------------------------------------------ benchmark */

#define L Bench_i64
#define T i64
#define L_TID T_LISTS
#define B_TID CY_T_BYTES
#define L_HASPTR 0
#define L_EQ PLAIN_EQ
#define L_LT PLAIN_LT
typedef struct Bench_i64 { CY_LIST_FIELDS(i64) } Bench_i64;
#include "list.h"

typedef struct Ent_bench CY_DICT_ENTRY(i64, i64) Ent_bench;
typedef struct Bench_dict { CY_DICT_FIELDS(Ent_bench) } Bench_dict;
#define D Bench_dict
#define E Ent_bench
#define K i64
#define V i64
#define D_TID T_DICT
#define E_TID T_ENT_II
#define K_HASH cy_hash_i64
#define K_EQ PLAIN_EQ
#define K_REPR(sb, k) cy_sb_i64(sb, k)
#include "dict.h"

static int compare_i64(const void* a, const void* b) { i64 x = *(const i64*)a, y = *(const i64*)b; return (x > y) - (x < y); }
static int compare_f64(const void* a, const void* b) { f64 x = *(const f64*)a, y = *(const f64*)b; return (x > y) - (x < y); }
static void report(const char* what, f64 seconds, i64 n) { printf("  %-46s %8.2f ns/op\n", what, seconds * 1e9 / (f64)n); fflush(stdout); }

static __attribute__((noinline)) Bench_i64* bench_push(i64 n) {
  Bench_i64* l = Bench_i64_new(0);
  for (i64 i = 0; i < n; i++) Bench_i64_push(l, i);
  return l;
}
static __attribute__((noinline)) void bench_count(Bench_dict* d, const i64* keys, i64 n) {
  for (i64 i = 0; i < n; i++) { bool is_new; ++*Bench_dict_slot(d, keys[i], &is_new); }
}
static void bench(void) {
  light = true;
  f64 t = now();
  Bench_i64* l = bench_push(100000000);
  report("list push, 100M ints", now() - t, 100000000);
  CHECK(CY_LEN(l) == 100000000 && l->data[99999999] == 99999999);
  i64 n = 10000000;
  l = Bench_i64_new(n);
  i64* q = malloc((size_t)n * sizeof(i64));
  static const char* const names[] = { "random 64-bit", "random in 0..1e6", "sorted", "reversed", "sorted + 1000 random" };
  for (int shape = 0; shape < 5; shape++) {
    char label[80];
    for (i64 i = 0; i < n; i++) q[i] = shape == 0 ? (i64)rnd() : shape == 1 ? below(1000000) : shape == 3 ? n - i : shape == 4 && i >= n - 1000 ? below(n) : i;
    Bench_i64_clear(l);
    Bench_i64_append_raw(l, q, n);
    t = now();
    Bench_i64_sort(l, false);
    snprintf(label, sizeof label, "list sort, 10M ints, %s", names[shape]);
    report(label, now() - t, n);
    t = now();
    qsort(q, (size_t)n, sizeof(i64), compare_i64);
    report("  C qsort", now() - t, n);
    CHECK(memcmp(q, l->data, (size_t)n * sizeof(i64)) == 0);
  }
  List_f64* f = List_f64_new(n);
  f64* qf = (f64*)malloc((size_t)n * sizeof(f64));
  for (i64 i = 0; i < n; i++) { qf[i] = (f64)(rnd() >> 11) * 0x1p-53; List_f64_push(f, qf[i]); }
  t = now(); List_f64_sort(f, false); report("list sort, 10M floats in 0..1", now() - t, n);
  t = now(); qsort(qf, (size_t)n, sizeof(f64), compare_f64); report("  C qsort", now() - t, n);
  CHECK(memcmp(qf, f->data, (size_t)n * sizeof(f64)) == 0);
  for (i64 distinct = 1000; distinct <= 10000000; distinct *= 100) {
    if (distinct == 100000000 / 10) distinct = 10000000;
    char label[80];
    for (i64 i = 0; i < n; i++) q[i] = below(distinct);
    Bench_dict* d = Bench_dict_new(0);
    t = now(); bench_count(d, q, n);
    snprintf(label, sizeof label, "dict[int, int] += 1, 10M ops, %lld keys", (long long)distinct);
    report(label, now() - t, n);
    i64 sum = 0;
    for (i64 i = 0; (i = Bench_dict_next(d, i)) >= 0; i++) sum += d->ents[i].val;
    CHECK(sum == n);
    i64 hits = 0;
    t = now();
    for (i64 i = 0; i < n; i++) hits += Bench_dict_has(d, q[i] + distinct / 2);
    snprintf(label, sizeof label, "  lookups, half of them absent (%lld%% hits)", (long long)(hits * 100 / n));
    report(label, now() - t, n);
  }
}

/* ------------------------------------------------------------------ main */

static void run_tests(void) {
  for (int i = 0; i < POOL; i++) {
    int len = snprintf(pool_text[i], sizeof pool_text[i], i < 2 || i / 2 % 3 ? "k%03d" : "k%03d, a longer text", i / 2);
    pool[i] = cy_s_lit(pool_text[i], (size_t)len);
  }
#define RUN(...) (rng_state = 12345, bomb = -1, printf("%s\n", #__VA_ARGS__), fflush(stdout), __VA_ARGS__)
#define RUN_LIST(X) RUN(test_List_##X());
#define RUN_SORT(X) RUN(test_sort_List_##X());
#define RUN_SCAN(X) RUN(test_scan_List_##X());
  RUN_LIST(i64) RUN_LIST(f64) RUN_LIST(u8) RUN_LIST(str) RUN_LIST(Rec) RUN_LIST(Big)
  SCALARS(RUN_SORT) RUN_SORT(str) RUN_SORT(Rec) RUN_SORT(Big) RUN_SORT(Enum)
  SCALARS(RUN_SCAN) RUN_SCAN(str) RUN_SCAN(Rec) RUN_SCAN(Enum)
  RUN(test_sort_key());
  RUN(test_list_interference());
  RUN(test_list_edges());
  RUN(test_sort_cost());
  static const u64 masks[] = { ~0ull, 0, 3, 7ull << 32, 0xFF000000FFull };
  for (int i = 0; i < 5; i++) {
    bad_hash = masks[i];
    printf("hash mask %llx\n", (unsigned long long)bad_hash);
    RUN(test_Dict_ii(), test_Dict_sr(), test_Dict_rs());
    RUN(test_Set_i(), test_Set_s());
  }
  RUN(test_dict_edges());
#ifdef TC_WITH_RUNTIME
  RUN(test_gc());
#endif
  printf("all passed\n");
}

#ifndef TC_WITH_RUNTIME
int main(int argc, char** argv) {
  if (argc > 1 && strcmp(argv[1], "bench") == 0) bench(); else run_tests();
  return 0;
}
#else
static const u32 list_ptrs[] = { offsetof(List_i64, data) }, rec_ptrs[] = { offsetof(Rec, s) + 1 }; /* texts: + 1 */
static const u32 pair_ptrs[] = { 1, 16 + offsetof(Rec, s) + 1 }, pair_rec_ptrs[] = { 8 + offsetof(Rec, s) + 1 }, pair_str_ptrs[] = { 8 + 1 };
static const u32 table_ptrs[] = { offsetof(Dict_ii, ents), offsetof(Dict_ii, index) };
static const u32 sr_ptrs[] = { offsetof(Ent_sr, key) + 1, offsetof(Ent_sr, val) + offsetof(Rec, s) + 1 };
static const u32 rs_ptrs[] = { offsetof(Ent_rs, key) + offsetof(Rec, s) + 1, offsetof(Ent_rs, val) + 1 }, s_ptrs[] = { offsetof(Ent_s, key) + 1 };
static const u32 pair_ss_ptrs[] = { 1, 17 }, ss_ptrs[] = { offsetof(Ent_ss, key) + 1, offsetof(Ent_ss, val) + 1 };
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1 };
const CyType cy_types[] = { CY_BUILTIN_TYPES,
  { "Exception", CY_RECORD, sizeof(CyExc), 2, exc_ptrs, 0, 0, 0 },
  { "list", CY_RECORD, sizeof(List_i64), 1, list_ptrs, 0, 0, 0 },
  { "buf[Rec]", CY_ARRAY, sizeof(Rec), 1, rec_ptrs, 0, 0, 0 },
  { "pair[i64, Rec]", CY_ARRAY, 8 + sizeof(Rec), 1, pair_rec_ptrs, 0, 0, 0 },
  { "pair[str, Rec]", CY_ARRAY, 16 + sizeof(Rec), 2, pair_ptrs, 0, 0, 0 },
  { "pair[f32, str]", CY_ARRAY, 24, 1, pair_str_ptrs, 0, 0, 0 },
  { "dict", CY_RECORD, sizeof(Dict_ii), 2, table_ptrs, 0, 0, 0 },
  { "set", CY_RECORD, sizeof(Set_i), 2, table_ptrs, 0, 0, 0 },
  { "ents[int, int]", CY_LEAF, sizeof(Ent_ii), 0, 0, 0, 0, 0 },
  { "ents[str, Rec]", CY_ARRAY, sizeof(Ent_sr), 2, sr_ptrs, 0, 0, 0 },
  { "ents[Rec, str]", CY_ARRAY, sizeof(Ent_rs), 2, rs_ptrs, 0, 0, 0 },
  { "ents[str]", CY_ARRAY, sizeof(Ent_s), 1, s_ptrs, 0, 0, 0 },
  { "pair[str, str]", CY_ARRAY, 32, 2, pair_ss_ptrs, 0, 0, 0 },
  { "ents[str, str]", CY_ARRAY, sizeof(Ent_ss), 2, ss_ptrs, 0, 0, 0 } };
const u32 cy_type_count = T_COUNT;
void** const cy_globals[] = { NULL };
const u32 cy_global_count = 0;
const CyFuncInfo cy_funcs[] = { { 0 } };
const u32 cy_func_count = 0;
/* One class stands for all of them, so only the messages are checked in this mode. */
const u32 cy_exc_tid[CY_E_COUNT] = { [0 ... CY_E_COUNT - 1] = T_EXC };
void cy_user_main(void) { if (cy_argc > 1 && strcmp(cy_argv[1], "bench") == 0) bench(); else run_tests(); }
#endif

/* ================================================================== list model check for one type */
#elif defined(TC_LIST)

#ifndef TC_T
#define TC_T TC_LIST
#define TC_EQ PLAIN_EQ
#define TC_LT PLAIN_LT
#define TC_BUF CY_T_BYTES
#define TC_PTR 0
#else
#define TC_PTR 1
#endif
#define LIST CY_CAT(List_, TC_LIST)
#define F(name) CY_CAT(LIST, _##name)
#ifndef CY_CAT
#define CY_CAT_(a, b) a##b
#define CY_CAT(a, b) CY_CAT_(a, b)
#endif
#define L LIST
#define T TC_T
#define L_TID T_LISTS
#define B_TID TC_BUF
#define L_HASPTR TC_PTR
#ifdef TC_EQ
#define L_EQ TC_EQ
#endif
#define L_LT TC_LT
#include "list.h"

typedef TC_T F(elem);
#define ELEM F(elem)
#define MAKE() _Generic((ELEM*)0, i64*: make_i64, f64*: make_f64, u8*: make_u8, i8*: make_i8, u16*: make_u16, i16*: make_i16, \
  u32*: make_u32, i32*: make_i32, u64*: make_u64, f32*: make_f32, bool*: make_bool, CyS*: make_str, Rec*: make_rec, Big*: make_big)()

static CY_UNUSED void CY_CAT(check_, LIST)(LIST* l) {
  i64 n = CY_LEN(l), cap = CY_CAP(l);
  CHECK(0 <= n && n <= cap && (cap > 0) == (l->data != NULL));
  /* the elements are an object of their own, or lie in the one of the list behind its header (see L_(whole_)) */
  if (cap && ((const CyObj*)(const void*)((const char*)l->data - 8))->flags & CY_FIRST) {
    CHECK((const char*)l->data == (const char*)l + CY_WHOLE_AT && !TC_PTR && cap == (i64)((cy_usable_size(l) - CY_WHOLE_AT) / sizeof(ELEM)));
  } else if (cap) CHECK(cap == (i64)((cy_usable_size((char*)l->data - 8) - 8) / sizeof(ELEM)));
  if (TC_PTR && !light) for (i64 i = n; i < cap; i++) { static const ELEM zero; CHECK(memcmp(&l->data[i], &zero, sizeof(ELEM)) == 0); }
}
static void F(same)(LIST* l, const ELEM* m, i64 n) {
  CY_CAT(check_, LIST)(l);
  CHECK(CY_LEN(l) == n);
  CHECK(n == 0 || memcmp(l->data, m, (size_t)n * sizeof(ELEM)) == 0);
}
#ifndef TC_SORT_ONLY
/* Reference slice: lists the selected indices by walking them one at a time */
static i64 F(select)(i64 len, i64 lo, i64 hi, i64 step, int has, i64* out) {
  i64 n = 0;
  if (step > 0) {
    lo = !(has & 1) ? 0 : lo < 0 ? (lo + len < 0 ? 0 : lo + len) : lo;
    hi = !(has & 2) ? len : hi < 0 ? hi + len : hi > len ? len : hi;
    for (i64 i = lo; i < hi; i += step) out[n++] = i;
  } else {
    lo = !(has & 1) ? len - 1 : lo < 0 ? lo + len : lo >= len ? len - 1 : lo;
    hi = !(has & 2) ? -1 : hi < 0 ? (hi + len < 0 ? -1 : hi + len) : hi;
    for (i64 i = lo; i > hi && i >= 0; i += step) out[n++] = i;
  }
  return n;
}

static void CY_CAT(test_, LIST)(void) {
  enum { MAX = 4000 };
  ELEM* m = malloc(MAX * 4 * sizeof(ELEM)); ELEM* tmp = malloc(MAX * 4 * sizeof(ELEM));
  i64* sel = malloc(MAX * 4 * sizeof(i64));
  int rounds = ROUNDS(sizeof(ELEM) > 100 ? 10 : 60);
  for (int round = 0; round < rounds; round++) {
    LIST* l = F(new)(below(3) ? 0 : below(100));
    i64 n = 0;
    for (int op = 0; op < 400; op++) {
      ELEM v = MAKE();
      i64 i = below(2 * n + 3) - n - 1, lo = below(2 * n + 5) - n - 2, hi = below(2 * n + 5) - n - 2;
      i64 step = below(2) ? 1 : (below(2) ? 1 : -1) * (1 + below(4));
      int has = (int)below(4);
      switch (n > MAX ? 7 : below(20)) {
        case 0: case 1: case 2: F(push)(l, v); m[n++] = v; break;
        case 3: if (n) { ELEM x = F(pop)(l, &loc); CHECK(memcmp(&x, &m[--n], sizeof x) == 0); } break;
        case 4: {
          if (i < -n || i >= n) { if (n) RAISES(CY_E_INDEX, NULL, F(pop_at)(l, i, &loc)); break; }
          i64 j = i < 0 ? i + n : i;
          ELEM x = F(pop_at)(l, i, &loc);
          CHECK(memcmp(&x, &m[j], sizeof x) == 0);
          for (n--; j < n; j++) m[j] = m[j + 1];
          break;
        }
        case 5: case 6: {
          i64 j = i < 0 ? i + n : i;
          if (j < 0) j = 0;
          if (j > n) j = n;
          F(insert)(l, i, v);
          for (i64 k = n++; k > j; k--) m[k] = m[k - 1];
          m[j] = v;
          break;
        }
        case 7: F(clear)(l); n = 0; break;
        case 8: for (i64 k = 0; k < 7; k++) m[n + k] = MAKE(); F(append_raw)(l, m + n, 7); n += 7; break;
        case 9: if (n < 700) { for (i64 k = 0; k < n; k++) m[n + k] = m[k]; F(extend)(l, l); n *= 2; } break;
        case 10: {
          i64 c = F(select)(n, lo, hi, step, has, sel);
          for (i64 k = 0; k < c; k++) tmp[k] = m[sel[k]];
          F(same)(F(slice)(l, lo, hi, step, has, &loc), tmp, c);
          F(same)(l, m, n);
          break;
        }
        case 11: { /* slice assignment, sometimes from the list itself */
          i64 c = F(select)(n, lo, hi, step, has, sel), k = 0;
          bool self = below(4) == 0;
          LIST* src = l;
          if (!self) { src = F(new)(0); for (i64 w = step == 1 ? below(20) : below(4) ? c : below(20); w > 0; w--) F(push)(src, MAKE()); }
          i64 sn = CY_LEN(src);
          if (step != 1) {
            if (sn != c) { RAISES(CY_E_VALUE, NULL, F(set_slice)(l, lo, hi, step, has, src, &loc)); break; }
            if (sn) memcpy(tmp, src->data, (size_t)sn * sizeof(ELEM));
            F(set_slice)(l, lo, hi, step, has, src, &loc);
            for (; k < c; k++) m[sel[k]] = tmp[k];
          } else {
            i64 at = !(has & 1) ? 0 : lo < 0 ? (lo + n < 0 ? 0 : lo + n) : lo > n ? n : lo;
            memcpy(tmp, m, (size_t)at * sizeof(ELEM));
            if (sn) memcpy(tmp + at, src->data, (size_t)sn * sizeof(ELEM));
            memcpy(tmp + at + sn, m + at + c, (size_t)(n - at - c) * sizeof(ELEM));
            F(set_slice)(l, lo, hi, step, has, src, &loc);
            n += sn - c;
            memcpy(m, tmp, (size_t)n * sizeof(ELEM));
          }
          break;
        }
        case 12: {
          i64 c = F(select)(n, lo, hi, step, has, sel), w = 0;
          F(del_slice)(l, lo, hi, step, has, &loc);
          for (i64 k = 0; k < n; k++) { bool hit = false; for (i64 q = 0; q < c; q++) hit |= sel[q] == k; if (!hit) m[w++] = m[k]; }
          n = w;
          break;
        }
        case 13: if (n) { i64 j = below(n); F(del_at)(l, j - (below(2) ? n : 0), &loc); for (n--; j < n; j++) m[j] = m[j + 1]; } else RAISES(CY_E_INDEX, NULL, F(del_at)(l, 0, &loc)); break;
        case 14: {
          LIST* o = F(filled)(v, below(3) ? below(40) : below(5000) - 5, &loc);
          for (i64 k = 0; k < CY_LEN(o); k++) CHECK(memcmp(&o->data[k], &v, sizeof v) == 0);
          CY_CAT(check_, LIST)(o);
          LIST* c = F(concat)(l, o);
          memcpy(tmp, m, (size_t)n * sizeof(ELEM));
          i64 more = CY_LEN(o) < MAX ? CY_LEN(o) : 0;
          for (i64 k = 0; k < more; k++) tmp[n + k] = v;
          if (more) F(same)(c, tmp, n + more);
          break;
        }
        case 15: if (n < 1000) {
          i64 times = below(5) - 1, c = times < 0 ? 0 : n * times;
          for (i64 k = 0; k < c; k++) tmp[k] = m[k % n];
          F(same)(F(repeat)(l, times, &loc), tmp, c);
          break;
        } break;
        case 16: F(reverse)(l); for (i64 k = 0; k < n / 2; k++) { ELEM t = m[k]; m[k] = m[n - 1 - k]; m[n - 1 - k] = t; } break;
        case 17: { LIST* c = F(copy)(l); F(same)(c, m, n); F(push)(c, v); F(same)(l, m, n); l = below(2) ? l : F(copy)(l); break; }
        case 18: F(reserve)(l, below(2) ? n + below(50) : below(50)); break;
#ifdef TC_EQ
        case 19: {
          i64 at = -1, count = 0, start = below(3) ? 0 : i;
          i64 from = start < 0 ? (start + n < 0 ? 0 : start + n) : start;
          for (i64 k = n - 1; k >= 0; k--) { bool eq = TC_EQ(m[k], v); count += eq; if (eq && k >= from) at = k; }
          CHECK(F(find)(l, v, start) == at);
          CHECK(F(count)(l, v) == count);
          LIST* c = F(copy)(l);
          bool nan_free = true;
          for (i64 k = 0; k < n; k++) nan_free &= TC_EQ(m[k], m[k]);
          CHECK(F(eq)(l, c) == nan_free && F(eq)(l, l));
          if (n) { F(pop)(c, &loc); CHECK(!F(eq)(l, c)); }
          if (count) {
            F(remove)(l, v, &loc);
            i64 j = 0;
            while (!TC_EQ(m[j], v)) j++;
            for (n--; j < n; j++) m[j] = m[j + 1];
          } else RAISES(CY_E_VALUE, "list.remove(x): x not in list", F(remove)(l, v, &loc));
          break;
        }
#endif
      }
      F(same)(l, m, n);
    }
    sweep();
  }
  free(m); free(tmp); free(sel);
}

#endif
/* Reference: bottom-up stable merge sort. reverse: descending, equal elements keep their order */
static void F(reference)(ELEM* a, i64 n, bool reverse) {
  ELEM* b = malloc((size_t)(n + 1) * sizeof(ELEM));
  for (i64 w = 1; w < n; w *= 2) {
    for (i64 lo = 0; lo < n; lo += 2 * w) {
      i64 i = lo, mid = lo + w < n ? lo + w : n, j = mid, hi = lo + 2 * w < n ? lo + 2 * w : n, k = lo;
      while (i < mid || j < hi) {
        bool right = i == mid || (j < hi && (reverse ? TC_LT(a[i], a[j]) : TC_LT(a[j], a[i])));
        b[k++] = right ? a[j++] : a[i++];
      }
    }
    memcpy(a, b, (size_t)n * sizeof(ELEM));
  }
  free(b);
}
static void CY_CAT(test_sort_, LIST)(void) {
  int rounds = ROUNDS(sizeof(ELEM) > 100 ? 120 : 700);
  for (int round = 0; round < rounds; round++) {
    i64 n = round < 100 ? round : round % 100 == 0 ? below(60000) : below(1500);
    ELEM* m = malloc((size_t)(n + 1) * sizeof(ELEM));
    int shape = (int)below(8);
    i64 few = 1 + below(20);
    for (i64 i = 0; i < n; i++) m[i] = shape == 1 && i >= few ? m[i % few] : MAKE();
    if (shape >= 2 && shape < 7) { /* sorted, reversed, sorted + random tail, sawtooth, organ pipe */
      i64 part = shape == 4 ? n - n / 20 : shape == 5 ? n / 3 : shape == 6 ? n / 2 : n;
      if (part) F(reference)(m, part, shape == 3);
      if (shape >= 5) F(reference)(m + part, n - part, shape == 6);
    }
    LIST* l = F(new)(n);
    F(append_raw)(l, m, n);
    bool reverse = below(2);
    F(reference)(m, n, reverse);
    F(sort)(l, reverse);
    F(same)(l, m, n);
    free(m);
    sweep();
  }
}

#ifdef TC_EQ
/* Searching and comparing scalars goes many elements at a time: every length, position and alignment */
static void CY_CAT(test_scan_, LIST)(void) {
  for (int round = 0; round < ROUNDS(20000); round++) {
    i64 n = below(round % 8 ? 40 : 300), start = below(n + 3), at = -1, count = 0, differ = below(n + 1);
    LIST* l = F(new)(0);
    ELEM v = MAKE();
    i64 often = below(2) ? 1000000 : 1 + below(50);
    for (i64 i = 0; i < n; i++) { /* v is rare */
      ELEM x = MAKE();
      while (TC_EQ(x, v)) x = MAKE();
      F(push)(l, below(often) == 1 ? v : x);
    }
    for (i64 i = n - 1; i >= 0; i--) if (TC_EQ(l->data[i], v)) { count++; if (i >= start) at = i; }
    CHECK(F(find)(l, v, start) == at && F(count)(l, v) == count);
    LIST* c = F(copy)(l);
    CHECK(F(eq)(l, c));
    if (differ < n) {
      bool same = TC_EQ(c->data[differ], v);
      c->data[differ] = v;
      CHECK(F(eq)(l, c) == same && F(eq)(c, l) == same);
    }
    sweep();
  }
}
#endif

#undef F
#undef ELEM
#undef MAKE
#undef LIST
#undef TC_PTR
#undef TC_SORT_ONLY
#undef TC_LIST
#undef TC_T
#undef TC_EQ
#undef TC_LT
#undef TC_BUF

/* ================================================================== dict / set model check for one type */
#else

#ifdef TC_DICT
#define TABLE TC_DICT
#define D TC_DICT
#define V TC_V
#define D_TID T_DICT
#define V_EQ TC_VEQ
#else
#define TABLE TC_SET
#define S TC_SET
#define S_TID T_SET
#endif
#define E TC_ENT
#define K TC_K
#define E_TID TC_ENT_TID
#define K_HASH TC_HASH
#define K_EQ TC_KEQ
#ifdef TC_QUICK
#define K_QUICK TC_QUICK
#endif
#define K_REPR TC_REPR
#ifdef TC_DICT
#include "dict.h"
#else
#include "set.h"
#endif
#define F(name) CY_CAT(TABLE, _##name)

/* Validates every invariant of the table */
static void CY_CAT(check_, TABLE)(TABLE* d) {
  i64 live = 0, indexed = 0;
  if (!d->ents) { CHECK(!d->index && d->count == 0 && d->used == 0 && d->cap == 0 && d->mask == 0 && d->tags == 0); return; }
  if (!d->index) { /* a small table: one byte of `tags` for each entry, 0 where there is none */
    static const TC_ENT none;
    CHECK(d->mask == 0 && (d->cap == 5 || d->cap == CY_FEW) && d->used <= d->cap && (d->cap == CY_FEW || d->tags >> 8 * d->cap == 0));
    for (i64 e = 0; e < d->cap; e++) {
      const u64 h = d->ents[e].hash, tag = d->tags >> 8 * e & 0xFF;
      if (h == 0) { CHECK(tag == 0 && memcmp(&d->ents[e], &none, sizeof none) == 0); continue; }
      CHECK(e < d->used && tag == cy_tag(h));
      live++;
    }
    CHECK(live == d->count && (d->used == 0 || d->ents[d->used - 1].hash));
    return;
  }
  u64 mask = (u64)d->mask;
  const u32* slots = d->index + 2;
  CHECK(((mask + 1) & mask) == 0 && d->used <= d->cap && d->cap == (mask > 7 ? (i64)(mask + 1) / 2 : 5));
  static const TC_ENT zero;
  for (i64 e = 0; e < d->cap; e++) {
    u64 h = d->ents[e].hash;
    if (h == 0) { CHECK(memcmp(&d->ents[e], &zero, sizeof zero) == 0); continue; }
    CHECK(e < d->used);
    live++;
    u64 i = h & mask & ~3ull; /* no empty slot in the groups before the key's own */
    while (slots[i] && (i64)(slots[i] & mask) != e + 1) i = (i + 1) & mask;
    if (!slots[i]) for (u64 g = i | 3; i < g && (i64)(slots[i] & mask) != e + 1;) i++;
    CHECK(slots[i] == (((u32)(h >> 32) & ~(u32)mask) | (u32)(e + 1)));
    /* what is fetched ahead for this key: the entry itself, or one before it in the group that only looks like it (without a tag, an empty slot does) */
    const TC_ENT* g = F(ahead_guess_)(d, h);
    CHECK(!g || (g >= d->ents && g < d->ents + d->used && g->hash));
    if ((i & ~3ull) == (h & mask & ~3ull) && (slots[i] & ~(u32)mask)) CHECK(g == &d->ents[e] || (g && (slots[i] & ~(u32)mask) == ((u32)(g->hash >> 32) & ~(u32)mask)));
    g = F(ahead_guess_)(d, rnd());
    CHECK(!g || (g >= d->ents && g < d->ents + d->used && g->hash));
  }
  for (u64 i = 0; i <= mask; i++) indexed += slots[i] != 0;
  CHECK(live == d->count && indexed == live && (d->used == 0 || d->ents[d->used - 1].hash));
}
static void F(unique)(TABLE* d) {
  CY_CAT(check_, TABLE)(d);
  for (i64 e = 0; e < d->used; e++)
    for (i64 f = 0; f < e; f++) if (d->ents[e].hash && d->ents[e].hash == d->ents[f].hash) CHECK(!TC_KEQ(d->ents[e].key, d->ents[f].key));
}

typedef struct F(model) { i64 n; struct { i64 id; TC_K key;
#ifdef TC_DICT
  TC_V val;
#endif
} at[256]; } F(model);
#define MODEL F(model)

static i64 F(model_find)(const MODEL* m, i64 id) { for (i64 i = 0; i < m->n; i++) if (m->at[i].id == id) return i; return -1; }
static void F(model_del)(MODEL* m, i64 i) { memmove(&m->at[i], &m->at[i + 1], (size_t)(--m->n - i) * sizeof m->at[0]); }
/* Same keys (the very same objects), same order, same values */
static void F(same)(TABLE* d, const MODEL* m) {
  CY_CAT(check_, TABLE)(d);
  CHECK(d->count == m->n);
  i64 i = 0, seen = 0;
  while ((i = F(next)(d, i)) >= 0) {
    CHECK(seen < m->n && memcmp(&d->ents[i].key, &m->at[seen].key, sizeof(TC_K)) == 0);
#ifdef TC_DICT
    CHECK(memcmp(&d->ents[i].val, &m->at[seen].val, sizeof(TC_V)) == 0);
#endif
    i++; seen++;
  }
  CHECK(seen == m->n);
}

static TABLE* F(target);
static i64 F(target_ids);
/* What user code may do to a table while it is being probed */
static void F(meddle)(void) {
  TABLE* d = F(target);
  bool is_new;
  switch (below(4)) {
    case 0: for (i64 i = 0; i < F(target_ids); i++) { TC_K k = TC_KEY(i); F(put_)(d, k, F(hash_)(k), &is_new); } break;
    case 1: F(clear)(d); break;
    case 2: F(del)(d, TC_KEY(below(F(target_ids)))); break;
    case 3: for (int i = 0; i < 5; i++) { TC_ENT e = { 0 }; if (F(popitem)(d, &e)) { TC_K k = TC_KEY(below(F(target_ids))); F(put_)(d, k, F(hash_)(k), &is_new); } } break;
  }
}

#ifdef TC_SET
static void F(model_add)(MODEL* m, i64 id, TC_K key) {
  if (F(model_find)(m, id) >= 0) return;
  m->at[m->n].id = id; m->at[m->n++].key = key;
}
static void F(algebra)(TABLE* a, const MODEL* ma, i64 ids) {
  static MODEL mb, r;
  TABLE* b = F(new)(0);
  mb.n = 0;
  for (i64 k = below(2) ? below(ids * 2) : below(4); k > 0; k--) {
    i64 id = below(ids); TC_K key = TC_KEY(id);
    F(add)(b, key); F(model_add)(&mb, id, key);
  }
  if (below(4) == 0) { b = F(copy)(a); mb = *ma; }
  F(same)(b, &mb);
  r = *ma;
  for (i64 i = 0; i < mb.n; i++) F(model_add)(&r, mb.at[i].id, mb.at[i].key);
  F(same)(F(union)(a, b), &r);
  TABLE* c = F(copy)(a);
  F(update)(c, b); F(same)(c, &r); F(update)(c, c); F(same)(c, &r);
  i64 common = 0;
  const MODEL *p = mb.n < ma->n ? &mb : ma, *q = p == ma ? &mb : ma;
  r.n = 0;
  for (i64 i = 0; i < p->n; i++) {
    i64 at = F(model_find)(q, p->at[i].id);
    if (at < 0) continue;
    F(model_add)(&r, p->at[i].id, mb.n == ma->n ? mb.at[at].key : p->at[i].key); /* of two sets of one size the second one gives the elements */
    common++;
  }
  F(same)(F(inter)(a, b), &r);
  r.n = 0;
  for (i64 i = 0; i < ma->n; i++) if (F(model_find)(&mb, ma->at[i].id) < 0) F(model_add)(&r, ma->at[i].id, ma->at[i].key);
  F(same)(F(diff)(a, b), &r);
  for (i64 i = 0; i < mb.n; i++) if (F(model_find)(ma, mb.at[i].id) < 0) F(model_add)(&r, mb.at[i].id, mb.at[i].key);
  F(same)(F(symdiff)(a, b), &r);
  CHECK(F(subset)(a, b) == (common == ma->n) && F(subset)(b, a) == (common == mb.n));
  CHECK(F(eq)(a, b) == (common == ma->n && common == mb.n) && F(eq)(a, a));
}
#endif

static void CY_CAT(test_, TABLE)(void) {
  static MODEL m;
  for (int round = 0; round < ROUNDS(60); round++) {
    TABLE* d = F(new)(below(2) ? 0 : below(60));
    i64 ids = 1 + below(round % 2 ? 12 : 200);
    m.n = 0;
    for (int op = 0; op < 500; op++) {
      i64 id = below(ids), at = F(model_find)(&m, id);
      TC_K key = TC_KEY(id);
      switch (below(16)) {
#ifdef TC_DICT
        case 0: case 1: case 2: case 3: {
          TC_V val = TC_VAL();
          F(set)(d, key, val);
          if (at < 0) { at = m.n++; m.at[at].id = id; m.at[at].key = key; }
          m.at[at].val = val;
          break;
        }
        case 4: case 5: {
          TC_V* v = F(find)(d, key);
          CHECK((v != NULL) == (at >= 0));
          if (v) { TC_V w = F(get)(d, key, &loc); CHECK(memcmp(v, &m.at[at].val, sizeof *v) == 0 && memcmp(v, &w, sizeof w) == 0); }
          else RAISES(CY_E_KEY, NULL, F(get)(d, key, &loc));
          break;
        }
        case 6: {
          if (at < 0) { RAISES(CY_E_KEY, NULL, F(pop)(d, key, &loc)); break; }
          TC_V v = F(pop)(d, key, &loc);
          CHECK(memcmp(&v, &m.at[at].val, sizeof v) == 0);
          F(model_del)(&m, at);
          break;
        }
        case 7: {
          bool is_new;
          static TC_V const none;
          TC_V* v = F(slot)(d, key, &is_new);
          CHECK(is_new == (at < 0));
          if (is_new) { CHECK(memcmp(v, &none, sizeof none) == 0); at = m.n++; m.at[at].id = id; m.at[at].key = key; m.at[at].val = none; }
          break;
        }
        case 8: { /* update and equality */
          TABLE* o = F(new)(0);
          TABLE* c = F(copy)(d);
          F(update)(d, d);
          CHECK(F(eq)(c, d) && F(eq)(d, d));
          for (i64 k = below(ids); k > 0; k--) {
            i64 other = below(ids), j = F(model_find)(&m, other); TC_K k2 = TC_KEY(other);
            if (F(has)(o, k2)) continue;
            TC_V val = TC_VAL();
            F(set)(o, k2, val);
            if (j < 0) { j = m.n++; m.at[j].id = other; m.at[j].key = k2; }
            m.at[j].val = val;
          }
          F(update)(d, o);
          if (d->count) {
            i64 e = F(next)(d, 0);
            TABLE* z = F(new)(0); /* same contents, other order */
            for (i64 k = m.n - 1; k >= 0; k--) F(set)(z, m.at[k].key, m.at[k].val);
            CHECK(F(eq)(z, d) && F(eq)(d, z));
            CHECK(F(del)(z, d->ents[e].key) && !F(eq)(z, d));
          }
          break;
        }
#else
        case 0: case 1: case 2: case 3: CHECK(F(add)(d, key) == (at < 0)); F(model_add)(&m, id, key); break;
        case 4: case 5: case 6: {
          if (at < 0) { RAISES(CY_E_KEY, NULL, F(remove)(d, key, &loc)); break; }
          F(remove)(d, key, &loc);
          F(model_del)(&m, at);
          break;
        }
        case 7: if (m.n) { TC_K k = F(pop)(d, &loc); m.n--; CHECK(memcmp(&k, &m.at[m.n].key, sizeof k) == 0); } else RAISES(CY_E_KEY, NULL, F(pop)(d, &loc)); break;
        case 8: F(algebra)(d, &m, ids); break;
#endif
        case 9: CHECK(F(has)(d, key) == (at >= 0)); break;
        case 10: case 11: CHECK(F(del)(d, key) == (at >= 0)); if (at >= 0) F(model_del)(&m, at); break;
        case 12: {
          TC_ENT e = { 0 };
          CHECK(F(popitem)(d, &e) == (m.n > 0));
          if (m.n) { m.n--; CHECK(memcmp(&e.key, &m.at[m.n].key, sizeof(TC_K)) == 0); }
          break;
        }
        case 13: { TABLE* c = F(copy)(d); F(same)(c, &m); if (below(2)) d = c; break; }
        case 14: if (below(10) == 0) { F(clear)(d); m.n = 0; } break;
        case 15: { /* user code that throws, then user code that changes the table: it must stay valid */
          TABLE* c = F(copy)(d);
          CyHandler h;
          bool is_new;
          bomb = below(4);
          if (CY_TRY(h)) { if (below(2)) F(put_)(c, key, F(hash_)(key), &is_new); else F(del)(c, key); CY_POP(h); }
          bomb = -1;
          CY_CAT(check_, TABLE)(c);
          F(target) = c; F(target_ids) = ids;
          TABLE* o = F(copy)(d); /* same keys: many comparisons */
          bomb = below(4); sabotage = F(meddle);
          switch (below(6)) {
            case 0: F(put_)(c, key, F(hash_)(key), &is_new); break;
            case 1: F(del)(c, key); break;
            case 2: F(has)(c, key); break;
#ifdef TC_DICT
            case 3: F(update)(c, o); break;
            case 4: F(update)(o, c); break;
            case 5: F(eq)(o, c); break;
#else
            case 3: F(update)(c, o); CY_CAT(check_, TABLE)(F(inter)(o, c)); break;
            case 4: F(update)(o, c); CY_CAT(check_, TABLE)(F(symdiff)(c, o)); break;
            case 5: F(eq)(o, c); CY_CAT(check_, TABLE)(F(diff)(o, c)); break;
#endif
          }
          bomb = -1; sabotage = NULL;
          F(unique)(c);
          F(unique)(o);
          break;
        }
      }
      F(same)(d, &m);
    }
    sweep();
  }
}

#undef F
#undef MODEL
#undef TABLE
#undef TC_DICT
#undef TC_SET
#undef TC_ENT
#undef TC_K
#undef TC_V
#undef TC_ENT_TID
#undef TC_KEY
#undef TC_HASH
#undef TC_KEQ
#undef TC_QUICK
#undef TC_REPR
#undef TC_VAL
#undef TC_VEQ
#endif
