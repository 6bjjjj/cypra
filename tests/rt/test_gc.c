/* Tests of runtime/gc.c.
   Alone:          gcc -std=gnu17 -O2 [-DCY_MT] tests/rt/test_gc.c runtime/gc.c -o test_gc
   White box:      gcc -std=gnu17 -O2 -DCY_TEST_WHITEBOX tests/rt/test_gc.c -o test_gc   (includes gc.c, checks every heap invariant)
   With str/os.c:  add -DCY_TEST_FULL and the other runtime sources.
   test_gc          all tests          test_gc bench     allocation benchmarks
   test_gc list50m  a 50-million-node list (about 1 GB)
   test_gc fuzz N   N rounds of random allocations; the white box build checks the heap all the time
   Tiny heap:       add "-DMAIN_HEAP=((u64)64<<20)" "-DTHREAD_HEAP=((u64)64<<20)" "-DMARK_STACK_ENTRIES(n)=16384", run test_gc oom
   Any program:     CY_GC_STRESS=n collects after every n allocated bytes (1 = at every allocation) and overwrites dead objects. */
#ifdef CY_TEST_WHITEBOX
#ifndef CY_GC_SOURCE
#define CY_GC_SOURCE "../../runtime/gc.c"
#endif
#include CY_GC_SOURCE
#else
#include "../../runtime/internal.h"
#endif
#if !defined CY_TEST_FULL && !defined cy_getenv
#include <stdlib.h>
const char* cy_getenv(const char* name) { return getenv(name); } /* os.c has it */
#endif
#include <stdio.h>
#include <sys/stat.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#else
#include <pthread.h>
#include <sys/wait.h>
#include <time.h>
#endif

void* cy_alloc_final(size_t size, u32 tid);
void cy_gc_external(size_t bytes);

/* ------------------------------------------------------------------ what the compiler would emit */

enum { T_NODE = CY_T_USER, T_CONS, T_TREE, T_PTRBUF, T_PAIRBUF, T_LIST, T_FIN, T_FIN2, T_FIN_NEW, T_FIN_RAISE, T_WIDE, T_BARE, T_DOT, T_WORD, T_TEXTBUF, T_TEXTS, T_TEXTPAIRS, T_EXC };

typedef struct Node { CyObj h; struct Node* kid[4]; u64 id; u64 size; u64 data[]; } Node;
typedef struct Cons { CyObj h; struct Cons* next; } Cons;
typedef struct Tree { CyObj h; struct Tree *l, *r; } Tree;
typedef struct Pair { Node* a; i64 n; Node* b; } Pair;
typedef struct List { CY_LIST_FIELDS(void*) } List;
typedef struct Fin { CyObj h; i64 id; } Fin;
typedef struct Texts { CyObj h; CyS s; Node* n; CyS t; } Texts;
typedef struct TextPair { i64 n; CyS s; } TextPair;
typedef struct Wide { CyObj h; u64 pad[40]; struct Wide* link; } Wide; /* pointer outside the first cache line */

/* Without a header; the program keeps a number in the low four bits of the references to them */
typedef struct Bare { uintptr_t kid; struct Word* word; u64 id, twin; } Bare;
typedef struct Dot { u64 id, twin; } Dot;
/* An address, unless the top bit of the second word is set: then both words are the text itself */
typedef struct TextVal { u64 a, b; } TextVal;
typedef struct Word { CyObj h; u64 id; TextVal t; uintptr_t dot; } Word;

static i64 fin_count, fin2_count;
static void on_fin(void* o) { fin_count += ((Fin*)o)->id; }
static void on_fin2(void* o) { /* finalizers may allocate and collect */
  for (int i = 0; i < 1000; i++) cy_alloc(64, CY_T_BYTES);
  cy_gc_collect();
  fin2_count += ((Fin*)o)->id;
}

static void on_fin_new(void* o) { for (int i = 0; i < 2; i++) ((Fin*)cy_alloc_final(sizeof(Fin), T_FIN))->id = 1; }
static void on_fin_raise(void* o) { fin_count++; cy_fail_none(NULL); }

static const u32 node_ptrs[] = { offsetof(Node, kid[0]), offsetof(Node, kid[1]), offsetof(Node, kid[2]), offsetof(Node, kid[3]) };
static const u32 cons_ptrs[] = { offsetof(Cons, next) };
static const u32 tree_ptrs[] = { offsetof(Tree, l), offsetof(Tree, r) };
static const u32 pair_ptrs[] = { offsetof(Pair, a), offsetof(Pair, b) };
static const u32 wide_ptrs[] = { offsetof(Wide, link) };
static const u32 bare_ptrs[] = { offsetof(Bare, kid), offsetof(Bare, word) };
static const u32 word_ptrs[] = { offsetof(Word, t) | 1, offsetof(Word, dot) };
static const u32 text_ptr[] = { 1 };
static const u32 texts_ptrs[] = { offsetof(Texts, s) + 1, offsetof(Texts, n), offsetof(Texts, t) + 1 };
static const u32 textpair_ptrs[] = { offsetof(TextPair, s) + 1 };
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1 };
#define EXC(name, parent) { name, CY_RECORD, sizeof(CyExc), 2, exc_ptrs, parent, 0, 0 }
const CyType cy_types[] = {
  CY_BUILTIN_TYPES,
  { "Node", CY_RECORD, sizeof(Node), 4, node_ptrs, 0, 0, 0 },
  { "Cons", CY_RECORD, sizeof(Cons), 1, cons_ptrs, 0, 0, 0 },
  { "Tree", CY_RECORD, sizeof(Tree), 2, tree_ptrs, 0, 0, 0 },
  { "buf[Node]", CY_ARRAY, sizeof(void*), 1, cy_zero_ptr, 0, 0, 0 },
  { "buf[Pair]", CY_ARRAY, sizeof(Pair), 2, pair_ptrs, 0, 0, 0 },
  { "list[Node]", CY_RECORD, sizeof(List), 1, cy_list_ptrs, 0, 0, 0 },
  { "Fin", CY_LEAF, sizeof(Fin), 0, 0, 0, on_fin, 0 },
  { "Fin2", CY_LEAF, sizeof(Fin), 0, 0, 0, on_fin2, 0 },
  { "FinNew", CY_LEAF, sizeof(Fin), 0, 0, 0, on_fin_new, 0 },
  { "FinRaise", CY_LEAF, sizeof(Fin), 0, 0, 0, on_fin_raise, 0 },
  { "Wide", CY_RECORD, sizeof(Wide), 1, wide_ptrs, 0, 0, 0 },
  { "Bare", CY_RECORD, sizeof(Bare), 2, bare_ptrs, 0, 0, 0 },
  { "Dot", CY_LEAF, sizeof(Dot), 0, 0, 0, 0, 0 },
  { "Word", CY_RECORD, sizeof(Word), 2, word_ptrs, 0, 0, 0 },
  { "buf[Text]", CY_ARRAY, sizeof(TextVal), 1, text_ptr, 0, 0, 0 },
  { "Texts", CY_RECORD, sizeof(Texts), 3, texts_ptrs, 0, 0, 0 },
  { "buf[TextPair]", CY_ARRAY, sizeof(TextPair), 1, textpair_ptrs, 0, 0, 0 },
  EXC("Exception", 0), EXC("ValueError", T_EXC), EXC("IndexError", T_EXC), EXC("KeyError", T_EXC), EXC("TypeError", T_EXC),
  EXC("ZeroDivisionError", T_EXC), EXC("OverflowError", T_EXC), EXC("NoneError", T_EXC), EXC("OSError", T_EXC),
  EXC("FileNotFoundError", T_EXC + CY_E_OS), EXC("RuntimeError", T_EXC), EXC("AssertionError", T_EXC),
  EXC("MemoryError", T_EXC), EXC("EOFError", T_EXC), EXC("StopIteration", T_EXC),
};
const u32 cy_type_count = sizeof cy_types / sizeof *cy_types;
const u32 cy_exc_tid[CY_E_COUNT] = { T_EXC, T_EXC + 1, T_EXC + 2, T_EXC + 3, T_EXC + 4, T_EXC + 5, T_EXC + 6, T_EXC + 7,
                                     T_EXC + 8, T_EXC + 9, T_EXC + 10, T_EXC + 11, T_EXC + 12, T_EXC + 13, T_EXC + 14 };

static void* root;             /* global roots */
static List* root_list;
static CyS root_text;
void** const cy_globals[] = { (void**)(void*)&root, (void**)(void*)&root_list, (void**)(void*)((char*)&root_text + 1) };
const u32 cy_global_count = 3;
#define NCUR_TEST (CY_NCLASSES + 6) /* the bare types use classes 3 and 5 */

/* ------------------------------------------------------------------ stand-ins for str.c, os.c and thread.c */

#ifndef CY_TEST_FULL
CY_TEXT_FN(cy_str_new, CY_V(const char*, data), CY_V(i64, len)) {
  CyS s = CY_S_NONE;
  if (len <= 15) { memcpy(&s, data, (size_t)len); s.b |= CY_S_TAG(len); return s; }
  char* p = (char*)cy_alloc(sizeof(CyObj) + (size_t)len, CY_T_BYTES) + sizeof(CyObj);
  memcpy(p, data, (size_t)len);
  return CY_SL(p, (u64)len | CY_S_WHOLE);
}
CY_TEXT_FN(cy_str_new_lossy, CY_V(const char*, data), CY_V(i64, len)) { return cy_str_new(data, len); }
CY_TEXT_FN(cy_str_z, CY_V(const char*, z)) { return cy_str_new(z, (i64)strlen(z)); }
CY_TEXT_FN(cy_str_owned, CY_V(const char*, data), CY_V(i64, len), CY_V(i64, conts)) { return len <= 15 ? cy_str_new(data, len) : CY_SL(data, (u64)len); }
void cy_sb_reserve(CySB* sb, i64 extra) {
  i64 cap = (sb->len + extra) * 2;
  char* p = (char*)cy_alloc((size_t)cap + 8, CY_T_BYTES) + 8;
  memcpy(p, sb->p, (size_t)sb->len);
  sb->p = p; sb->cap = cap;
}
void cy_out(const char* data, i64 len) { fwrite(data, 1, (size_t)len, stdout); }
void cy_out_flush(void) { fflush(stdout); }
void cy_io_init(void) {}
void cy_out_rescue(void) { fflush(stdout); }
void cy_io_shutdown(void) { fflush(stdout); }
void cy_file_finalize(void* f) {}
void cy_owner_gone(void* o) {}
void cy_owner_more(void* copy, const void* src) {}
/* signals (os.c): none ever comes */
bool (*cy_sleep_hook)(f64 seconds);
u32 cy_signals;
bool cy_signal_here(void) { return false; }
bool cy_signal_throws(void) { return false; }
void cy_signal_answer(void) {}
void cy_signals_init(void) {}
void cy_signals_block(void) {}
void cy_signals_end(bool over) {}
void cy_die_interrupted(void) { exit(130); }
#ifdef CY_MT
void cy_task_finalize(void* t) {}
void cy_task_clone(void* copy, const void* src) {}
void cy_chan_finalize(void* c) {}
void cy_chan_clone(void* copy, const void* src) {}
#endif
#endif

/* ------------------------------------------------------------------ helpers */

static int failures;
#define CHECK(c) do { if (!(c)) { failures++; printf("FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); fflush(stdout); if (failures > 20) exit(1); } } while (0)

static f64 now(void) {
#ifdef _WIN32
  LARGE_INTEGER t, f;
  QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f);
  return (f64)t.QuadPart / (f64)f.QuadPart;
#else
  struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
  return (f64)t.tv_sec + 1e-9 * (f64)t.tv_nsec;
#endif
}
static f64 memory_mb(bool peak) {
#ifdef _WIN32
  PROCESS_MEMORY_COUNTERS c;
  K32GetProcessMemoryInfo(GetCurrentProcess(), &c, sizeof c);
  return (f64)(peak ? c.PeakPagefileUsage : c.PagefileUsage) / 1048576;
#else
  return 0;
#endif
}
static u64 rng_next(u64* s) { *s ^= *s << 13; *s ^= *s >> 7; *s ^= *s << 17; return *s; }

/* Overwrites the dead part of the stack so that stale pointers do not keep garbage alive. The arguments cover the four
   words that Win64 callers provide for their callees: at -O0 they are stored there. */
#define scrub() scrub4(0, 0, 0, 0)
static __attribute__((noinline)) void scrub4(i64 a, i64 b, i64 c, i64 d) {
  volatile char junk[16384];
  for (size_t i = 0; i < sizeof junk; i++) junk[i] = 0;
}
#define collect_clean() (scrub(), cy_gc_collect())

/* ------------------------------------------------------------------ random graphs against a shadow model */

typedef struct Shadow { u32 kid[4]; u64 size; uintptr_t where; } Shadow; /* `where` is inverted: invisible to the GC */

static u64 pattern(u64 id, u64 i) { return cy_mix(id * 1000003 + i); }

static u64 random_size(u64* rng) {
  u64 r = rng_next(rng), k = r % 100, x = r >> 8;
  if (k < 70) return x % 200;
  if (k < 90) return x % 2000;
  if (k < 98) return x % 12000;
  if (k < 99) return x % 80000;
  return x % 300000;
}

typedef struct Graph { u32 nroots, nshadow; Shadow* sh; u32* root_id; u64 rng; u64 verified; } Graph;

static Node* new_node(Graph* g, u32 id) {
  u64 size = random_size(&g->rng), words = size / 8;
  Node* n = cy_alloc(sizeof(Node) + words * 8, T_NODE);
  for (int i = 0; i < 4; i++) CHECK(!n->kid[i]);
  for (u64 i = 0; i < words; i++) if (n->data[i]) { CHECK(!"fresh memory is zero"); break; }
  CHECK(n->h.flags == 0 && cy_usable_size(n) >= sizeof(Node) + words * 8);
  n->id = id; n->size = words;
  for (u64 i = 0; i < words; i++) n->data[i] = pattern(id, i);
  g->sh[id] = (Shadow){ { 0 }, words, ~(uintptr_t)n };
  return n;
}

static void check_node(Graph* g, Node* n, u32 id) {
  CHECK(n->h.tid == T_NODE && n->id == id && n->size == g->sh[id].size && (uintptr_t)n == ~g->sh[id].where);
  for (u64 i = 0; i < n->size; i++) if (n->data[i] != pattern(id, i)) { CHECK(!"payload intact"); break; }
  g->verified++;
}

static __attribute__((noinline)) u64 verify_graph(Graph* g, List* roots) {
  u8* seen = calloc(g->nshadow, 1);
  Node** todo = malloc(sizeof *todo * g->nshadow);
  size_t n = 0;
  u64 bytes = 0;
  for (u32 i = 0; i < g->nroots; i++) {
    Node* r = roots->data[i];
    CHECK((r != NULL) == (g->root_id[i] != 0));
    if (r && !seen[g->root_id[i]]) { seen[g->root_id[i]] = 1; check_node(g, r, g->root_id[i]); todo[n++] = r; }
  }
  while (n) {
    Node* o = todo[--n];
    const Shadow* s = &g->sh[o->id];
    bytes += cy_usable_size(o);
    for (int k = 0; k < 4; k++) {
      CHECK((o->kid[k] != NULL) == (s->kid[k] != 0));
      if (o->kid[k] && !seen[s->kid[k]]) { seen[s->kid[k]] = 1; check_node(g, o->kid[k], s->kid[k]); todo[n++] = o->kid[k]; }
    }
  }
  memset(todo, 0, sizeof *todo * g->nshadow);
  free(todo); free(seen);
  return bytes;
}

/* The roots hang from a list object on the stack of this function only. */
static __attribute__((noinline)) void test_graph(u64 seed, u32 nroots, u32 steps, bool exact) {
  Graph g = { nroots, steps + 1, calloc(steps + 1, sizeof(Shadow)), calloc(nroots, 4), seed, 0 };
  List* roots = cy_alloc(sizeof(List), T_LIST);
  roots->data = (void**)(void*)((char*)cy_alloc(8 + 8 * (size_t)nroots, T_PTRBUF) + 8);
  i64 gcs = cy_gc_count();
  for (u32 id = 1; id <= steps; id++) {
    Node* n = new_node(&g, id);
    u32 slot = (u32)(rng_next(&g.rng) % nroots);
    for (int k = 0; k < 4; k++) { /* point at things reachable from the roots, or close cycles */
      u32 other = (u32)(rng_next(&g.rng) % nroots);
      Node* o = roots->data[other];
      if (!o || rng_next(&g.rng) % 3 == 0) continue;
      n->kid[k] = o; g.sh[id].kid[k] = g.root_id[other];
      if (rng_next(&g.rng) % 4 == 0) { o->kid[k] = n; g.sh[g.root_id[other]].kid[k] = id; }
      else if (rng_next(&g.rng) % 2 == 0) { o->kid[k] = NULL; g.sh[g.root_id[other]].kid[k] = 0; }
    }
    roots->data[slot] = n; g.root_id[slot] = id;
    if (rng_next(&g.rng) % 5 == 0) { u32 z = (u32)(rng_next(&g.rng) % nroots); roots->data[z] = NULL; g.root_id[z] = 0; }
    if (id % (steps / 12) == 0) {
      n = NULL;
      u64 reachable = verify_graph(&g, roots);
      collect_clean();
      CHECK(verify_graph(&g, roots) == reachable);
      if (exact) CHECK((u64)cy_gc_live_bytes() >= reachable && (u64)cy_gc_live_bytes() <= reachable + reachable / 10 + (1 << 20));
    }
  }
  printf("  graph: %u steps, %u roots, %lld collections, %llu node checks\n", steps, nroots,
         (long long)(cy_gc_count() - gcs), (unsigned long long)g.verified);
  free(g.sh); free(g.root_id);
}

/* ------------------------------------------------------------------ shapes that stress the marker */

static __attribute__((noinline)) Cons* make_list(i64 n) {
  Cons* head = NULL;
  for (i64 i = 0; i < n; i++) { Cons* c = cy_alloc(sizeof(Cons), T_CONS); c->next = head; head = c; }
  return head;
}
static i64 list_length(const Cons* c) { i64 n = 0; for (; c; c = c->next) n++; return n; }

static __attribute__((noinline)) void hold_list(i64 n) { /* its frame, with any copy of the head, is gone afterwards */
  root = make_list(n);
  collect_clean();
  CHECK(cy_gc_live_bytes() >= n * 16);
  CHECK(list_length(root) == n);
}
static __attribute__((noinline)) void test_long_list(i64 n) {
  hold_list(n);
  root = NULL;
  collect_clean();
  CHECK(cy_gc_live_bytes() < n);
}

/* Every node of the spine also owns a leaf, a wide object and an array: the worst order for the mark stack. */
static __attribute__((noinline)) void test_comb(u32 n) {
  Node* head = NULL;
  for (u32 i = 0; i < n; i++) {
    Node* c = cy_alloc(sizeof(Node), T_NODE);
    c->id = i;
    c->kid[i % 4] = head;
    head = c;
    Node** arr = cy_alloc(8 + 8 * 12, T_PTRBUF);
    c->kid[(i + 1) % 4] = (Node*)(void*)arr;
    for (int k = 0; k < 12; k++) {
      Node* leaf = cy_alloc(sizeof(Node), T_NODE);
      leaf->id = i * 13u + (u32)k;
      memcpy((char*)arr + 8 + 8 * k, &leaf, 8);
    }
    Wide* w = cy_alloc(sizeof(Wide), T_WIDE);
    w->link = cy_alloc(sizeof(Wide), T_WIDE);
    w->link->pad[0] = i;
    c->kid[(i + 2) % 4] = (Node*)(void*)w;
  }
  collect_clean();
  collect_clean();
  for (u32 i = n; i-- > 0; head = head->kid[i % 4]) {
    if (head->id != i) { CHECK(!"spine intact"); break; }
    char* arr = (char*)head->kid[(i + 1) % 4];
    bool ok = true;
    for (int k = 0; k < 12; k++) { Node* leaf; memcpy(&leaf, arr + 8 + 8 * k, 8); ok &= leaf->h.tid == T_NODE && leaf->id == i * 13u + (u32)k; }
    ok &= ((Wide*)(void*)head->kid[(i + 2) % 4])->link->pad[0] == i;
    if (!ok) { CHECK(!"comb intact"); break; }
  }
}

/* Large arrays are scanned in chunks; elements with two pointers and a gap. */
static __attribute__((noinline)) void test_big_arrays(void) {
  enum { N = 300000 };
  List* l = cy_alloc(sizeof(List), T_LIST);
  l->data = (void**)(void*)((char*)cy_alloc(8 + sizeof(Pair) * N, T_PAIRBUF) + 8);
  for (i64 i = 0; i < N; i++) {
    Node* a = cy_alloc(sizeof(Node), T_NODE); a->id = (u64)i;
    ((Pair*)(void*)l->data)[i].a = a;
    ((Pair*)(void*)l->data)[i].n = -1;
    Node* b = cy_alloc(sizeof(Node), T_NODE); b->id = (u64)~i;
    ((Pair*)(void*)l->data)[i].b = b;
  }
  collect_clean();
  make_list(200000);
  const Pair* p = (const Pair*)(void*)l->data;
  bool ok = true;
  for (i64 i = 0; i < N; i++) ok &= p[i].a->id == (u64)i && p[i].b->id == (u64)~i && p[i].a->h.tid == T_NODE;
  CHECK(ok);
}

static __attribute__((noinline)) void test_cycles(void) {
  collect_clean();
  i64 before = cy_gc_live_bytes();
  for (int round = 0; round < 50; round++) {
    Node *first = NULL, *prev = NULL;
    for (int i = 0; i < 10000; i++) {
      Node* n = cy_alloc(sizeof(Node), T_NODE);
      if (prev) { prev->kid[0] = n; n->kid[1] = prev; } else first = n;
      prev = n;
    }
    prev->kid[0] = first; first->kid[1] = prev; first->kid[2] = first;
  }
  collect_clean();
  CHECK(cy_gc_live_bytes() < before + (2 << 20));
}

/* ------------------------------------------------------------------ interior pointers */

static __attribute__((noinline)) char* interior(size_t size, size_t at, u8 fill) {
  char* o = cy_alloc(size, CY_T_BYTES);
  memset(o + 8, fill, size - 8);
  return o + at;
}
static int churn_length = 300000;
static __attribute__((noinline)) void churn(void) {
  for (int i = 0; i < churn_length; i++) memset((char*)cy_alloc(8 + (size_t)(i % 97) * 16, CY_T_BYTES) + 8, 0xEE, (size_t)(i % 97) * 16);
}
static __attribute__((noinline)) void test_interior(void) {
  static const size_t sizes[] = { 24, 48, 1000, 3000, 8192, 8200, 20000, 32000, 40000, 70000, 1000000 };
  enum { N = sizeof sizes / sizeof *sizes };
  char* volatile mid[N];   /* only pointers into the middle or to the last byte */
  for (int i = 0; i < N; i++) mid[i] = interior(sizes[i], i % 2 ? sizes[i] - 1 : sizes[i] / 2, (u8)(i + 1));
  scrub();
  for (int r = 0; r < 3; r++) { churn(); cy_gc_collect(); }
  for (int i = 0; i < N; i++) {
    const char* o = mid[i] - (i % 2 ? sizes[i] - 1 : sizes[i] / 2);
    bool ok = ((const CyObj*)(const void*)o)->tid == CY_T_BYTES;
    for (size_t k = 8; k < sizes[i]; k++) ok &= o[k] == (char)(i + 1);
    CHECK(ok);
  }
  /* a list object that is only reachable from the heap, whose data pointer is interior */
  root_list = cy_alloc(sizeof(List), T_LIST);
  root_list->data = (void**)(void*)interior(5000, 8, 77);
  scrub();
  churn(); cy_gc_collect(); churn();
  bool ok = true;
  for (int k = 0; k < 4992; k++) ok &= ((char*)root_list->data)[k] == 77;
  CHECK(ok);
  /* addresses that are not objects */
  volatile uintptr_t junk[8] = { (uintptr_t)root_list | 7, (uintptr_t)root_list->data + (64 << 20), (uintptr_t)root_list & ~(uintptr_t)0xFFFF,
                                 (uintptr_t)&junk, 1, ~(uintptr_t)0, (uintptr_t)root_list->data - (64 << 10), 0 };
  cy_gc_collect();
  CHECK(junk[4] == 1);
  root_list = NULL;
}

/* An address of an object that died in an earlier collection is left on the stack. Its old bytes still hold a text, and where the bytes of that text
   were lies an object with a reference by now: that one must keep what it refers to. */
static __attribute__((noinline)) void make_dead(uintptr_t hidden[2]) { /* inverted: invisible to the GC */
  Texts* o = cy_alloc(sizeof(Texts), T_TEXTS);
  char* text = interior(64, 8, 'x');
  o->s = CY_SL(text, 40);
  hidden[0] = ~(uintptr_t)o;
  hidden[1] = ~(uintptr_t)(text - 8);
  root = cy_alloc(sizeof(Texts), T_TEXTS); /* a living neighbour: a block without one is given back as a whole */
}
static __attribute__((noinline)) bool make_successor(uintptr_t hidden) {
  for (int i = 0; i < 100000; i++) {
    Node* n = cy_alloc(64, T_NODE);
    if ((uintptr_t)n != ~hidden) continue;
    n->kid[0] = (Node*)(void*)interior(208, 0, 0x5A);
    n->kid[1] = root;
    root = n;
    for (int k = 0; k < 100; k++) { Node* front = cy_alloc(80, T_NODE); front->kid[0] = root; root = front; } /* the collector comes to n late */
    return true;
  }
  return false;
}
static __attribute__((noinline)) bool kid_lives(uintptr_t hidden) { /* with the address in `hidden` on the stack during a collection */
  scrub();
  volatile uintptr_t stale[2] = { ~hidden, 0 };
  cy_gc_collect();
  CHECK(stale[1] == 0);
  stale[0] = 0;
  churn();
  const Node* n = root;
  for (int k = 0; k < 100; k++) n = n->kid[0];
  const char* kid = (const char*)n->kid[0];
  bool ok = ((const CyObj*)(const void*)kid)->tid == CY_T_BYTES;
  for (int k = 8; k < 208; k++) ok &= kid[k] == 0x5A;
  root = NULL;
  return ok;
}
static __attribute__((noinline)) void test_dead_slots(void) {
  int met = 0;
  bool ok = true;
  for (int round = 0; round < 20 && ok; round++) {
    uintptr_t hidden[2];
    make_dead(hidden);
    collect_clean(); collect_clean();
    if (!make_successor(hidden[1])) continue;
    met++;
    ok = kid_lives(hidden[0]);
    CHECK(ok);
  }
  if (!getenv("CY_GC_STRESS")) CHECK(met > 10);
}
/* The same without a collection in between: the list buffer of a variable is older than a region, texts of the region were put into it, and the
   region has given their memory back. Nobody uses the buffer any more, but its address is on the stack. */
static __attribute__((noinline)) void leave_text_behind(uintptr_t hidden[2]) {
  Texts* old = cy_alloc(sizeof(Texts), T_TEXTS);
  CY_REGION(x, NCUR_TEST);
  cy_region_enter(&x.r, NULL, NCUR_TEST, NULL);
  char* text = interior(64, 8, 'x');
  old->s = CY_SL(text, 40);
  hidden[0] = ~(uintptr_t)old;
  hidden[1] = ~(uintptr_t)(text - 8);
  cy_region_leave(&x.r, NULL, NCUR_TEST, NULL);
}
static __attribute__((noinline)) void test_region_leftovers(void) {
  int met = 0;
  bool ok = true;
  for (int round = 0; round < 20 && ok; round++) {
    uintptr_t hidden[2];
    root = NULL;
    leave_text_behind(hidden);
    if (!make_successor(hidden[1])) continue;
    met++;
    ok = kid_lives(hidden[0]);
    CHECK(ok);
  }
  if (!getenv("CY_GC_STRESS")) CHECK(met > 10);
}
/* A chain of which each object leads to the next newer one, as the nodes of a cache that forgets the oldest: only the last one is in use. An open region
   remembers where the free memory of each class begins, which is the address of the first object of the chain. */
static __attribute__((noinline)) void make_chain(int n) {
  Node* last = NULL;
  for (int k = 0; k < n; k++) {
    Node* c = cy_alloc(sizeof(Node), T_NODE);
    if (last) last->kid[0] = c;
    root = last = c;
  }
}
static __attribute__((noinline)) void test_region_chain(void) {
  collect_clean();
  const i64 before = cy_gc_live_bytes();
  cy_alloc(sizeof(Node), T_NODE); /* a collection leaves no free memory behind that a region could remember */
  CY_REGION(x, NCUR_TEST);
  cy_region_enter(&x.r, NULL, NCUR_TEST, NULL);
  make_chain(200000);
  collect_clean(); collect_clean();
  CHECK(cy_gc_live_bytes() < before + (1 << 20));
  root = NULL;
  cy_region_leave(&x.r, NULL, NCUR_TEST, NULL);
}
/* An exception leaves the region without a word. What the region was granted, because it had been interrupted before, must not add up. */
static __attribute__((noinline)) void leave_without_a_word(CySite* site) {
  CY_REGION(x, NCUR_TEST);
  cy_region_enter(&x.r, NULL, NCUR_TEST, site);
  for (int k = 0; k < 20000; k++) cy_alloc(sizeof(Node), T_NODE);
}
static __attribute__((noinline)) void test_region_exceptions(void) {
  static CySite site;
  collect_clean();
  const i64 gcs = cy_gc_count();
  for (int k = 0; k < 400; k++) { site.used = 64; leave_without_a_word(&site); } /* half a GB in all */
  CHECK(cy_gc_count() - gcs > 20);
}
/* A text that was there before the region stays where it is: a copy of it each time would be garbage without end. */
static __attribute__((noinline)) void test_region_older_text(void) {
  static CySite site;
  char* b = cy_alloc(20008, CY_T_BYTES);
  memset(b + 8, 'x', 20000);
  root = b;
  collect_clean();
  CyS s = CY_SL(b + 8, 20000);
  for (int k = 0; k < 50; k++) {
    CY_REGION(x, NCUR_TEST);
    cy_region_enter(&x.r, NULL, NCUR_TEST, &site);
    cy_alloc(48, CY_T_BYTES);
    cy_region_leave_text(&s, &x.r, NULL, NCUR_TEST, &site);
    CHECK(CY_S_PTR(s) == b + 8);
  }
  root = NULL;
}
/* A function leaves the address of the oldest node on the stack. The next one has a frame in the same place and writes nothing there, so the collector takes the
   address for one in use, in every call again. The loop around both clears it. */
static __attribute__((noinline)) void leave_address(void) {
  volatile uintptr_t left[256];
  Node* first = cy_alloc(sizeof(Node), T_NODE);
  root = first;
  for (int k = 0; k < 256; k++) left[k] = (uintptr_t)first;
}
static __attribute__((noinline)) void lengthen(int n) {
  Node* last = root;
  for (int k = 0; k < n; k++) { Node* c = cy_alloc(sizeof(Node), T_NODE); last->kid[0] = c; root = last = c; }
}
static __attribute__((noinline)) void collect_above(void) {
  volatile uintptr_t gap[256];
  __asm__ volatile("" : : "r"(gap) : "memory");
  cy_gc_collect();
}
static __attribute__((noinline)) void test_sweep(void) {
  collect_clean();
  const i64 before = cy_gc_live_bytes();
  leave_address();
  for (int k = 0; k < 10; k++) { lengthen(50000); collect_above(); cy_sweep_stack(); }
  CHECK(cy_gc_live_bytes() < before + 2 * 50000 * 64); /* at most the nodes since the last time, whose addresses lengthen() may have left */
  root = NULL;
  /* The same with the frames of the collector itself where the address lies: they do not write all of their words either. */
  collect_clean();
  leave_address();
  for (int k = 0; k < 10; k++) { lengthen(50000); cy_gc_collect(); cy_sweep_stack(); }
  CHECK(cy_gc_live_bytes() < before + 2 * 50000 * 64);
  root = NULL;
}
/* The exception raised last can be asked for after the region in which it was raised and caught. */
static __attribute__((noinline)) void raise_and_catch(void) {
  static const CyLoc loc = { "f", "file.cyp", 7 };
  CyHandler h;
  if (CY_TRY(h)) { cy_fail_index(10, 3, &loc); CY_POP(h); }
}
static __attribute__((noinline)) void test_last_exception(void) {
  for (int round = 0; round < 50; round++) {
    CY_REGION(x, NCUR_TEST);
    cy_region_enter(&x.r, NULL, NCUR_TEST, NULL);
    for (int k = 0; k < round; k++) cy_alloc(48, CY_T_BYTES);
    raise_and_catch();
    cy_region_leave(&x.r, NULL, NCUR_TEST, NULL);
    for (int k = 0; k < 1000; k++) memset((char*)cy_alloc(48, CY_T_BYTES) + 8, 0xEE, 40);
    const CyExc* e = cy_th.extra;
    if (!e || e->h.tid != cy_exc_tid[CY_E_INDEX] || !e->loc || e->loc->line != 7) { CHECK(!"the last exception is whole"); break; }
  }
}
#ifdef CY_TEST_WHITEBOX
/* When the mark stack could not grow, all marked objects are looked at again: those without a header and without references have nothing to look at,
   and their first word is a number of the program. */
static __attribute__((noinline)) void test_overflow_leaves(void) {
  CyHeap* h = cy_th.heap;
  Dot* volatile keep[64];
  for (int k = 0; k < 64; k++) { keep[k] = cy_alloc_bare(sizeof(Dot), 5, T_DOT); keep[k]->id = 0xFFFFFFF0u - (u64)k * 0x01000001; }
  cy_gc_collect();
  h->overflow = true;
  recover_overflow(h);
  for (int k = 0; k < 64; k++) CHECK(keep[k]->id == 0xFFFFFFF0u - (u64)k * 0x01000001);
}
#else
static void test_overflow_leaves(void) {}
#endif

/* An object whose only reference is in one callee-saved register. */
#if defined(_WIN32) && defined(__x86_64__)
__attribute__((used, noinline)) void* reg_make(void) { return interior(64, 0, 0x5A); }
__attribute__((used, noinline)) void reg_collect(void) { collect_clean(); churn(); }
__attribute__((used, noinline)) int reg_check(const char* o) {
  bool ok = ((const CyObj*)(const void*)o)->tid == CY_T_BYTES;
  for (int k = 8; k < 64; k++) ok &= o[k] == 0x5A;
  return ok;
}
#define IN_REGISTER(r) do { \
    int ok; \
    __asm__ volatile("pushq %%rsp\n pushq (%%rsp)\n andq $-16,%%rsp\n subq $32,%%rsp\n call reg_make\n movq %%rax,%%" r "\n xorl %%eax,%%eax\n" \
                     "call reg_collect\n movq %%" r ",%%rcx\n call reg_check\n addq $32,%%rsp\n movq 8(%%rsp),%%rsp" \
                     : "=a"(ok) : : r, "rcx", "rdx", "r8", "r9", "r10", "r11", "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "memory", "cc"); \
    if (!ok) { CHECK(!"object in register " r " survives"); } \
  } while (0)
static __attribute__((noinline)) void test_register_roots(void) {
  IN_REGISTER("rbx"); IN_REGISTER("rsi"); IN_REGISTER("rdi"); IN_REGISTER("r12"); IN_REGISTER("r13"); IN_REGISTER("r14"); IN_REGISTER("r15");
  IN_REGISTER("xmm6"); IN_REGISTER("xmm7"); IN_REGISTER("xmm8"); IN_REGISTER("xmm9"); IN_REGISTER("xmm10"); IN_REGISTER("xmm11");
  IN_REGISTER("xmm12"); IN_REGISTER("xmm13"); IN_REGISTER("xmm14"); IN_REGISTER("xmm15");
}
#else
static void test_register_roots(void) {}
#endif

/* ------------------------------------------------------------------ growing buffers */

static __attribute__((noinline)) void test_grow(void) {
  enum { LISTS = 12 };
  List* l[LISTS];
  for (int i = 0; i < LISTS; i++) l[i] = cy_alloc(sizeof(List), T_LIST);
  u64 rng = 42;
  for (int round = 0; round < 6; round++) {
    for (int i = 0; i < LISTS; i++) { CY_SET_LEN(l[i], 0); CY_SET_CAP(l[i], 0); l[i]->data = NULL; }
    for (i64 step = 0; step < 1500000; step++) {
      u64 r = rng_next(&rng);
      List* x = l[r % 8 ? (r >> 8) % 2 : (r >> 8) % LISTS];
      i64 n = CY_LEN(x);
      if (n == CY_CAP(x)) {
        size_t want = 8 + (size_t)(n < 4 ? 4 : n + n / 2) * 8;
        char* old = x->data ? (char*)x->data - 8 : NULL;
        char* p = old ? cy_grow(old, 8 + (size_t)n * 8, want) : cy_alloc(want, CY_T_BYTES);
        size_t usable = cy_usable_size(p);
        CHECK(usable >= want && ((CyObj*)(void*)p)->tid == CY_T_BYTES);
        bool zero = true;
        for (size_t k = 8 + (size_t)n * 8; k + 8 <= usable; k += 8) { u64 v; memcpy(&v, p + k, 8); zero &= !v; }
        CHECK(zero);
        x->data = (void**)(void*)(p + 8);
        CY_SET_CAP(x, (i64)(usable - 8) / 8);
      }
      u64 v = pattern((u64)n, 5);
      memcpy(x->data + n, &v, 8);
      CY_SET_LEN(x, n + 1);
      if (step % 64 == 0) cy_alloc(8 + r % 60000, CY_T_BYTES);
    }
    for (int i = 0; i < LISTS; i++) {
      bool ok = true;
      for (i64 k = 0; k < CY_LEN(l[i]); k++) { u64 v; memcpy(&v, l[i]->data + k, 8); ok &= v == pattern((u64)k, 5); }
      CHECK(ok);
    }
  }
  /* shrinking `keep` in place clears the tail */
  char* p = cy_alloc(100000, CY_T_BYTES);
  memset(p + 8, 1, 99992);
  char* q = cy_grow(p, 1000, 100000);
  bool ok = q == p;
  for (int k = 1000; k < 100000; k++) ok &= !q[k];
  CHECK(ok && q[999] == 1);
}

/* Garbage of every size in turn must reuse the same memory. */
static __attribute__((noinline)) void test_reuse(void) {
  f64 before = memory_mb(false), peak = 0;
  for (int round = 0; round < 60; round++) {
    size_t size = (size_t)16 << (round * 7 % 18);
    for (size_t sum = 0; sum < (size_t)96 << 20; sum += size) {
      char* o = cy_alloc(size, CY_T_BYTES);
      if (o[size - 1] | o[size / 2] | o[8]) { CHECK(!"zeroed"); break; }
      memset(o + 8, 0xFF, size - 8);
    }
    f64 m = memory_mb(false);
    if (m > peak) peak = m;
  }
  printf("  reuse: 5.6 GB of garbage in 18 sizes, memory %.0f -> %.0f MB\n", before, peak);
  CHECK(peak < before + 260);
}

static __attribute__((noinline)) void hold_far_object(void) { /* above 4 GB of garbage */
  for (int i = 0; i < 64; i++) { char* p = cy_alloc((size_t)64 << 20, T_PTRBUF); memcpy(p + 8, &root, 8); root = p; }
  root = cy_alloc(100000, CY_T_BYTES);
}
static __attribute__((noinline)) void fill_and_drop(void) { root = make_list(20000000); }
static __attribute__((noinline)) void test_give_back(void) {
  fill_and_drop();
  f64 full = memory_mb(false);
  root = NULL;
  scrub();
  for (int i = 0; i < 6; i++) cy_gc_collect(); /* what was in use before the last four collections stays */
  f64 after = memory_mb(false);
  printf("  give back: %.0f MB with a 320 MB list, %.0f MB after dropping it\n", full, after);
  CHECK(after < full / 2 || !full);
  test_long_list(3000000); /* decommitted blocks are usable again */
  /* One object far up in an otherwise empty heap must not make every collection slow. */
  hold_far_object();
  f64 best = 1;
  for (int i = 0; i < 20; i++) { scrub(); f64 t = now(); cy_gc_collect(); t = now() - t; if (t < best) best = t; }
  printf("  collection in a heap that once held 4 GB: %.1f us\n", best * 1e6);
  CHECK(best < 200e-6);
  root = NULL;
}

/* ------------------------------------------------------------------ finalizers */

static __attribute__((noinline)) void make_finals(Fin** keep, int n) {
  for (int i = 0; i < n; i++) {
    Fin* f = cy_alloc_final(sizeof(Fin), T_FIN);
    f->id = 1;
    if (i % 10 == 0) keep[i / 10] = f;
  }
}
static __attribute__((noinline)) void test_finalizers(void) {
  Fin* keep[100];
  fin_count = 0;
  make_finals(keep, 1000);
  collect_clean();
  CHECK(fin_count >= 890 && fin_count <= 900);
  i64 first = fin_count;
  collect_clean();
  CHECK(fin_count >= first && fin_count <= 900);
  for (int i = 0; i < 100; i++) CHECK(keep[i]->id == 1);
  memset(keep, 0, sizeof keep);
  __asm__("" : : "r"(keep) : "memory");
  collect_clean();
  collect_clean();
  CHECK(fin_count >= 995 && fin_count <= 1000);
  fin2_count = 0;
  for (int i = 0; i < 50; i++) ((Fin*)cy_alloc_final(sizeof(Fin), T_FIN2))->id = 1;
  collect_clean();
  CHECK(fin2_count >= 45 && fin2_count <= 50);
}
/* Small objects that own a lot: files, tasks, Python objects. */
static __attribute__((noinline)) i64 most_pending(int n, size_t external) {
  i64 most = 0;
  fin_count = 0;
  for (int i = 1; i <= n; i++) {
    ((Fin*)cy_alloc_final(sizeof(Fin), T_FIN))->id = 1;
    if (external) cy_gc_external(external);
    if (i - fin_count > most) most = i - fin_count;
  }
  return most;
}
static __attribute__((noinline)) void test_external_memory(void) {
  collect_clean();
  i64 plain = most_pending(200000, 0), arrays = most_pending(5000, (size_t)8 << 20);
  printf("  owners alive at a time: %lld, %lld when each reports 8 MB\n", (long long)plain, (long long)arrays);
  CHECK(plain < 50000 && arrays < 20);
}
static __attribute__((noinline)) void drop_finals(int n, u32 tid) {
  for (int i = 0; i < n; i++) ((Fin*)cy_alloc_final(sizeof(Fin), tid))->id = 1;
}
static __attribute__((noinline)) void test_nasty_finalizers(void) {
  /* thousands of finalizers that all collect: they must not nest */
  fin2_count = 0;
  drop_finals(2000, T_FIN2);
  collect_clean();
  CHECK(fin2_count >= 1995 && fin2_count <= 2005); /* some may be left from the test before */
  /* an exception does not leave the finalizer, and the others still run */
  CyHandler h, *outer = cy_th.handlers;
  volatile bool raised = false;
  fin_count = 0;
  drop_finals(100, T_FIN_RAISE);
  if (CY_TRY(h)) { collect_clean(); CY_POP(h); } else raised = true;
  CHECK(!raised && fin_count >= 95 && cy_th.handlers == outer);
  /* finalizers that register new objects, also while the table is being extended (compared under CY_GC_STRESS, too) */
  collect_clean();
  fin_count = 0;
  for (int n = 1; n < 70; n++) { drop_finals(n, T_FIN_NEW); collect_clean(); }
  for (int i = 0; i < 3; i++) collect_clean();
  CHECK(fin_count >= 69 * 70 - 20 && fin_count <= 69 * 70);
}

/* ------------------------------------------------------------------ exceptions */

static const CyLoc loc1 = { "nofile.cyp", "f", 1, 1 }, loc2 = { "nofile.cyp", "g", 2, 1 };

static __attribute__((noinline)) void clobber(void) {
#ifdef __x86_64__
  __asm__ volatile("xorps %%xmm6,%%xmm6\n xorps %%xmm7,%%xmm7\n xorps %%xmm8,%%xmm8\n xorps %%xmm9,%%xmm9\n xorps %%xmm10,%%xmm10\n"
                   "xorps %%xmm11,%%xmm11\n xorps %%xmm12,%%xmm12\n xorps %%xmm13,%%xmm13\n xorps %%xmm14,%%xmm14\n xorps %%xmm15,%%xmm15\n"
                   "xor %%rbx,%%rbx\n xor %%rsi,%%rsi\n xor %%rdi,%%rdi\n xor %%r12,%%r12\n xor %%r13,%%r13\n xor %%r14,%%r14\n xor %%r15,%%r15"
                   : : : "xmm6", "xmm7", "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15",
                   "rbx", "rsi", "rdi", "r12", "r13", "r14", "r15");
#endif
  cy_raise(CY_E_VALUE, &loc1, "from %s %d", "clobber", 7);
}
static bool is_text(const CyExc* e, const char* want) {
  return cy_s_size(e->message) == (i64)strlen(want) && !memcmp(CY_S_DATA(e->message), want, strlen(want));
}

static __attribute__((noinline)) f64 test_registers(f64 a, f64 b, i64 x, i64 y) {
  const f64 v0 = a + b, v1 = a * b, v2 = a - b, v3 = a / b, v4 = a * 7, v5 = b * b, v6 = a * 3, v7 = b * 5, v8 = a + 9, v9 = b + 11;
  i64 i0 = x + y, i1 = x * y, i2 = x - y, i3 = x ^ y, i4 = x & y, i5 = x | y, i6 = x * 3, i7 = y * 5;
  CyHandler h;
  if (CY_TRY(h)) { clobber(); CY_POP(h); CHECK(false); }
  else CHECK(is_text(h.exc, "from clobber 7") && h.exc->loc == &loc1 && cy_isinstance(h.exc, T_EXC) && !cy_isinstance(h.exc, T_EXC + 2));
  CHECK(v0 == a + b && v1 == a * b && v2 == a - b && v3 == a / b && v4 == a * 7 && v5 == b * b && v6 == a * 3 && v7 == b * 5);
  CHECK(i0 == x + y && i1 == x * y && i2 == x - y && i3 == (x ^ y) && i4 == (x & y) && i5 == (x | y) && i6 == x * 3 && i7 == y * 5);
  return v0 + v1 + v2 + v3 + v4 + v5 + v6 + v7 + v8 + v9 + (f64)(i0 + i1 + i2 + i3 + i4 + i5 + i6 + i7);
}

static __attribute__((noinline)) i64 thrower(i64 depth, i64 kind) {
  if (depth == 0) {
    if (kind == 0) cy_fail_index(10, 3, &loc1);
    if (kind == 1) cy_fail_zerodiv(&loc1);
    if (kind == 2) cy_fail_none(&loc1);
    if (kind == 3) cy_fail_overflow(&loc1);
    return 0;
  }
  return thrower(depth - 1, kind) + 1;
}
static __attribute__((noinline)) i64 rethrower(i64 kind) { /* like try/finally */
  CyHandler h;
  if (CY_TRY(h)) { i64 r = thrower(5, kind); CY_POP(h); return r; }
  cy_throw(h.exc, NULL);
}

static __attribute__((noinline)) void test_exceptions(void) {
  static const char* const text[] = { "list index out of range", "division by zero", "value is None", "integer overflow" };
  static const char* const full[] = { "IndexError: list index out of range (index 10, length 3)", "ZeroDivisionError: division by zero",
                                      "NoneError: value is None", "OverflowError: integer overflow" };
  volatile f64 a = 2.5, b = 1.25; volatile i64 x = 123, y = 77;
  f64 r1 = test_registers(a, b, x, y);
  CHECK(r1 == test_registers(a, b, x, y));
  CyHandler* outer = cy_th.handlers;
  for (volatile i64 kind = 0; kind < 5; kind++) {
    CyHandler h;
    if (CY_TRY(h)) { i64 r = rethrower(kind); CY_POP(h); CHECK(kind == 4 && r == 5); }
    else {
      CHECK(kind < 4 && is_text(h.exc, text[kind]) && h.exc->loc == &loc1);
      CySB sb; cy_sb_init(&sb);
      cy_describe_exc(h.exc, &sb);
      CHECK(sb.len == (i64)strlen(full[kind]) && !memcmp(sb.p, full[kind], (size_t)sb.len));
    }
    CHECK(cy_th.handlers == outer);
  }
  /* an exception raised in a handler goes to the outer handler; the exception objects survive collections */
  CyHandler h1;
  if (CY_TRY(h1)) {
    CyHandler h2;
    if (CY_TRY(h2)) { thrower(3, 1); CY_POP(h2); CHECK(false); }
    else { churn(); cy_gc_collect(); CHECK(is_text(h2.exc, text[1])); cy_raise(CY_E_KEY, &loc2, "%s", "second"); }
    CY_POP(h1);
  } else { churn(); cy_gc_collect(); CHECK(is_text(h1.exc, "second") && h1.exc->loc == &loc2); }
  /* messages longer than the internal buffer */
  char* big = malloc(5001); memset(big, 'x', 5000); big[5000] = 0;
  if (CY_TRY(h1)) { cy_raise(CY_E_VALUE, NULL, "<%s>", big); }
  CHECK(cy_s_size(h1.exc->message) == 5002 && !h1.exc->loc);
  free(big);
  /* many throws in a loop: handlers do not leak */
  f64 t = now();
  volatile i64 caught = 0;
  for (volatile i64 i = 0; i < 200000; i++) {
    CyHandler h;
    if (CY_TRY(h)) { thrower(1, 2); CY_POP(h); } else caught++;
  }
  CHECK(caught == 200000 && cy_th.handlers == outer);
  printf("  raise + catch: %.0f ns\n", (now() - t) / 200000 * 1e9);
}

/* Texts in records, arrays and globals: a long one keeps the object that its bytes are in, wherever they start; the bytes of a short one are no
   address, whatever they look like. */
static CyS long_text(int i, i64 from) {
  char t[128];
  memset(t, 'a' + i % 26, sizeof t);
  CyS s = cy_str_new(t, 100);
  return CY_SL(CY_S_PTR(s) + from, (u64)(100 - from));
}
static bool long_ok(CyS s, int i, i64 from) {
  bool ok = cy_s_size(s) == 100 - from;
  for (i64 k = 0; ok && k < 100 - from; k++) ok = CY_S_PTR(s)[k] == 'a' + i % 26;
  return ok;
}
static __attribute__((noinline)) void hide_addresses(CyS* out, i64 n) { /* texts whose bytes are the addresses of objects */
  for (i64 i = 0; i < n; i++) { void* p = cy_alloc(4000, CY_T_BYTES); u64 a = (u64)(uintptr_t)p; out[i] = CY_SS(a, CY_S_TAG(8)); }
}
static __attribute__((noinline)) void test_texts(void) {
  enum { N = 3000 };
  List* l = cy_alloc(sizeof(List), T_LIST);
  l->data = (void**)(void*)((char*)cy_alloc(8 + N * 8, T_PTRBUF) + 8);
  root_list = l;
  TextPair* pairs = (TextPair*)(void*)((char*)cy_alloc(8 + N * sizeof(TextPair), T_TEXTPAIRS) + 8);
  CyS* list = (CyS*)(void*)((char*)cy_alloc(8 + N * sizeof(CyS), CY_T_BUF_STR) + 8);
  root_text = long_text(7, 84);
  for (int i = 0; i < N; i++) {
    Texts* x = cy_alloc(sizeof(Texts), T_TEXTS);
    l->data[i] = x;
    x->s = i % 3 ? long_text(i, i % 85) : cy_str_new("short", 5);
    x->t = i % 5 ? long_text(i + 1, 0) : CY_S_NONE;
    pairs[i] = (TextPair){ i, long_text(i + 2, i % 80) };
    list[i] = i % 7 ? long_text(i + 3, 1) : CY_S_EMPTY;
    if (i % 100 == 0) cy_gc_collect();
  }
  for (int round = 0; round < 3; round++) {
    for (int i = 0; i < 20000; i++) memset((char*)cy_alloc(108, CY_T_BYTES) + 8, 0xEE, 100);
    cy_gc_collect();
  }
  bool ok = long_ok(root_text, 7, 84);
  for (int i = 0; i < N; i++) {
    const Texts* x = l->data[i];
    ok &= (i % 3 ? long_ok(x->s, i, i % 85) : x->s.b == CY_S_TAG(5)) && (i % 5 ? long_ok(x->t, i + 1, 0) : !cy_s_has(x->t));
    ok &= long_ok(pairs[i].s, i + 2, i % 80) && (i % 7 ? long_ok(list[i], i + 3, 1) : list[i].b == CY_S_TAG(0));
  }
  CHECK(ok);
  hide_addresses(list, N);
  for (int i = 0; i < N; i++) pairs[i].s = list[i];
  root_text = list[0];
  cy_gc_collect();
  CHECK(cy_gc_live_bytes() < 3 << 20); /* 12 MB of objects are gone */
  root_list = NULL;
  root_text = CY_S_NONE;

  /* A number that is the address of an object, as an enum keeps it in a text that it does not have: it neither keeps the object alive nor hides
     from the collector what the object leads to. root -> x -> a -> b, and the text that is seen before a. */
  for (int k = 0; k < 4; k++) {
    Node* n[4];
    Texts* x = cy_alloc(sizeof(Texts), T_TEXTS);
    root = x;
    for (int i = 0; i < 4; i++) { n[i] = cy_alloc(sizeof(Node), T_NODE); n[i]->id = (u64)i + 77; if (i) n[i - 1]->kid[k] = n[i]; else x->n = n[0]; }
    x->s = x->t = CY_SS((u64)(uintptr_t)n[1 + k % 2], 0);
    memset(n, 0, sizeof n);
    for (int i = 0; i < 3; i++) { churn(); cy_gc_collect(); }
    int i = 0;
    for (const Node* p = x->n; p; p = p->kid[k], i++) CHECK(p->h.tid == T_NODE && p->id == (u64)i + 77);
    CHECK(i == 4);
  }
  root = NULL;
}

static void alloc_huge(size_t shift) { cy_alloc((size_t)1 << shift, CY_T_BYTES); }
static void grow_huge(size_t size) { cy_grow(cy_alloc(size, CY_T_BYTES), size, (size_t)-100); }
static bool runs_out(void (*f)(size_t), size_t arg) {
  CyHandler h;
  if (CY_TRY(h)) { f(arg); CY_POP(h); return false; }
  return h.exc->h.tid == cy_exc_tid[CY_E_MEMORY] && !memcmp(CY_S_DATA(h.exc->message), "out of memory", 13);
}
static __attribute__((noinline)) void test_memory_error(void) {
  for (int i = 40; i < 64; i += 3) CHECK(runs_out(alloc_huge, (size_t)i));
  CHECK(runs_out(grow_huge, 1000));
  CHECK(runs_out(grow_huge, 100000));
}

/* Needs a build with a tiny heap: fills it with live objects of every size until MemoryError, several times over. */
static void fill_heap(size_t size) {
  for (;;) {
    char* p = cy_alloc(size, T_PTRBUF);
    memcpy(p + 8, &root, 8);
    root = p;
  }
}
static void test_full_heap(void) {
  for (int round = 0; round < 3; round++) {
    for (size_t size = 16; size < (size_t)8 << 20; size = size * 3 / 2 / 16 * 16 + 16) {
      CHECK(runs_out(fill_heap, size));
      size_t n = 0;
      for (char* p = root; p; memcpy(&p, p + 8, 8), n++) if (((CyObj*)(void*)p)->tid != T_PTRBUF) { CHECK(!"chain intact"); break; }
      if (!round) printf("  %8zu bytes: %8zu objects, %.0f%% of the heap\n", size, n, 100.0 * (f64)(n * size) / (64 << 20));
      CHECK(runs_out(fill_heap, 16)); /* again, now that the spare block is gone */
      root = NULL;
      scrub();
    }
  }
}

#ifdef CY_TEST_WHITEBOX
static void check_heap(void);
/* Where long lists are placed: how many blocks of 64 KB were ever touched, which is what the system lets us pay for. */
static u32 touched(void) { u32 n = 0; for (u32 i = 0; i < cy_th.heap->ready; i++) n += cy_th.heap->blocks[i].dirty; return n; }
static char* grown(char* p, size_t have, size_t want, u32* moves) {
  while (have < want) {
    size_t next = have < (1 << 20) ? have * 2 : have + have / 2;
    char* q = p ? cy_grow(p, have, next) : cy_alloc(next, CY_T_BYTES);
    *moves += q != p && have >= 2 << 20;
    memset(q + 8, 1, next - 8);
    p = q; have = next;
  }
  return p;
}
static __attribute__((noinline)) void test_long_lists(void) {
  collect_clean(); collect_clean();
  if (cy_th.heap->stress || cy_th.heap->nblocks < 1 << 16) return;
  /* a list beside another one that grows, too: it moves once at most, and hardly any memory is touched twice */
  u32 before = touched(), moves = 0, small = 0;
  char *a = NULL, *b = NULL;
  size_t na = 0, nb = 0;
  for (size_t want = 1 << 16; want <= (size_t)64 << 20; want += want / 4) {
    a = grown(a, na ? na : 4096, want, &moves); na = MAX(want, na);
    b = grown(b, nb ? nb : 64, want / 64 + 64, &small); nb = want / 64 + 64;
    for (size_t k = 4096; k < na; k += 65536) CHECK(a[k] == 1);
  }
  printf("  a list of %zu MB beside another: moved %u times, %u MB touched\n", na >> 20, moves, (touched() - before) / 16);
  CHECK(moves <= 2);
  a = b = NULL;
  /* the same lists again and again, of other sizes each time: later rounds live on the memory of the first ones */
  u32 first = 0, now_ = 0;
  for (int round = 0; round < 24; round++) {
    size_t mb = (size_t)(20 + round % 5) << 20;
    char* volatile keep[5];
    for (int k = 0; k < 5; k++) { u32 m = 0; keep[k] = k & 1 ? cy_alloc(mb, CY_T_BYTES) : grown(NULL, 4096, mb >> k / 2, &m); memset(keep[k] + 8, k, 1 << 20); }
    for (int k = 0; k < 5; k++) CHECK(keep[k][1000] == k);
    for (int k = 0; k < 5; k++) keep[k] = NULL;
    scrub();
    cy_gc_collect();
    check_heap();
    now_ = touched();
    if (round == 5) first = now_;
  }
  printf("  lists of 20 MB made 24 times: %u MB touched after 6 rounds, %u MB at the end\n", first / 16, now_ / 16);
  CHECK(now_ <= first + first / 4);
}
static __attribute__((noinline)) void one_round(size_t bytes) {
  CY_REGION(x, NCUR_TEST);
  cy_region_enter(&x.r, NULL, NCUR_TEST, NULL);
  u32 m = 0;
  char* p = grown(NULL, 4096, bytes, &m);
  CHECK(p[bytes / 2] == 1);
  cy_region_leave(&x.r, NULL, NCUR_TEST, NULL);
}
/* A program whose garbage goes with the regions needs no collection, but after a peak its memory has to go back to the system all the same,
   and what every round uses must stay. */
static __attribute__((noinline)) void test_rounds(void) {
  CyHeap* h = cy_th.heap;
  if (h->stress || h->nblocks < 1 << 16) return;
  collect_clean(); collect_clean();
  { u32 m = 0; char* volatile p = grown(NULL, 4096, (size_t)300 << 20, &m); CHECK(p[1000] == 1); p = NULL; }
  scrub();
  const u32 peak = h->committed;
  for (int i = 0; i < 1500; i++) one_round((size_t)2 << 20);
  const u32 after = h->committed;
  i64 gcs = cy_gc_count();
  u32 least = after;
  for (int i = 0; i < 1500; i++) { one_round((size_t)2 << 20); least = MIN(least, h->committed); }
  check_heap();
  printf("  after a peak of %u MB: %u MB in rounds of 2 MB, never below %u MB, %lld collections in the last 1500 rounds\n", peak / 16, after / 16, least / 16, (long long)(cy_gc_count() - gcs));
  CHECK(peak > 300 * 16 && after < 64 * 16 && h->committed < 64 * 16);
}
#else
static void test_long_lists(void) {}
static void test_rounds(void) {}
#endif

/* Fills memory with live objects and garbage until MemoryError; it must come soon and leave the heap intact. */
static __attribute__((noinline)) void leak(size_t live, size_t garbage, int per) {
  for (;;) {
    char* p = cy_alloc(live, T_PTRBUF);
    memcpy(p + 8, &root, 8);
    root = p;
    for (int i = 0; i < per; i++) { p = cy_alloc(garbage, CY_T_BYTES); p[garbage - 1] = 1; }
  }
}
#ifdef _WIN32
/* Large objects need marks, room and whole pieces of 2 MB: whether one of them is refused depends on a few KB. Nearly all of the memory has to be of use, whatever the limit is. */
static __attribute__((noinline)) void test_large(size_t kb) {
  static const struct { size_t live, garbage; int per; } mix[] = { { 300000, 200000, 10 }, { 5 << 20, 64, 1000 }, { 5 << 20, 1 << 20, 2 }, { 2 << 20, 1 << 20, 1 } };
  for (volatile size_t i = 0; i < sizeof mix / sizeof *mix; i++) {
    CyHandler h;
    if (CY_TRY(h)) { leak(mix[i].live, mix[i].garbage, mix[i].per); }
    size_t n = 0;
    for (char* p = root; p; memcpy(&p, p + 8, 8)) n++;
    const size_t used = n * mix[i].live >> 10;
    if (used < kb * 7 / 10) { failures++; printf("FAILED limit %zu KB, objects of %zu bytes: only %zu KB of use\n", kb, mix[i].live, used); }
    root = NULL;
    collect_clean();
  }
}
#endif
static __attribute__((noinline)) void test_exhaustion(void) {
  static const struct { size_t live, garbage; int per; } mix[] = {
    { 64, 64, 0 }, { 64, 640, 1 }, { 1000, 5000, 3 }, { 40000, 100, 100 }, { 300000, 200000, 10 }, { 5 << 20, 64, 1000 }, { 100000, 90000, 20 } };
  for (volatile size_t i = 0; i < sizeof mix / sizeof *mix; i++) {
    CyHandler h;
    i64 gcs = cy_gc_count();
    if (CY_TRY(h)) { leak(mix[i].live, mix[i].garbage, mix[i].per); }
    CHECK(h.exc->h.tid == cy_exc_tid[CY_E_MEMORY]);
    size_t n = 0;
    for (char* p = root; p; memcpy(&p, p + 8, 8), n++) if (((CyObj*)(void*)p)->tid != T_PTRBUF) { CHECK(!"chain intact"); break; }
    gcs = cy_gc_count() - gcs;
    printf("  %zu-byte objects with %d times %zu bytes of garbage: %zu MB live, %lld collections\n", mix[i].live, mix[i].per, mix[i].garbage,
           n * mix[i].live >> 20, (long long)gcs);
    CHECK(n * mix[i].live > (size_t)50 << 20 && gcs < 150); /* of 100 MB; 40000 bytes take a block of 64 KB */
    root = NULL;
    collect_clean();
  }
}

/* ------------------------------------------------------------------ random allocations, growth and garbage */

#ifdef CY_TEST_WHITEBOX
static bool all_zero(const char* p, size_t n) {
  for (size_t i = 0; i < n; i += 8) { u64 w; memcpy(&w, p + i, 8); if (w) return false; }
  return true;
}
static void check_heap(void) {
  CyHeap* h = cy_th.heap;
  u8* seen = calloc(h->ready + 1, 1);
  u32 committed = 0;
  for (u32 b = 0; b < NBINS; b++) {
    CHECK(((h->binmask >> b) & 1) == (h->bins[b] != NIL));
    for (u32 i = h->bins[b], prev = NIL; i != NIL; prev = i, i = h->blocks[i].run.next) {
      const Block* x = &h->blocks[i];
      CHECK(x->run.n && 31 - (u32)__builtin_clz(x->run.n) == b && x->run.prev == prev && i + x->run.n <= h->top && h->blocks[i + x->run.n - 1].run.n == x->run.n);
      for (u32 k = i; k < i + x->run.n; k++) { CHECK(h->blocks[k].kind == FREE && !seen[k]); seen[k] = 1; }
    }
  }
  for (u32 c = 0; c < NCLASSES; c++) {
    bool found = h->at[c].block == NIL;
    for (u32 i = h->at[c].head; i != NIL; i = h->blocks[i].next) {
      CHECK(h->blocks[i].kind == SMALL && h->blocks[i].cls == c && !seen[i]);
      seen[i] = 2;
      found |= i == h->at[c].block;
    }
    CHECK(found);
  }
  for (u32 i = 0; i < h->ready; i++) {
    const Block* b = &h->blocks[i];
    const u64* m = marks_of(h, i);
    const char* p = at(h, (u64)i << BLOCK_SHIFT);
    committed += b->committed;
    CHECK(b->committed ? true : b->kind == FREE && !b->dirty);
    if (b->kind != SMALL) CHECK(b->slot == 0);
    CHECK(all_zero((const char*)texts_of(h, i), MARK_WORDS * 8));
    if (b->kind == FREE) {
      CHECK(all_zero((const char*)m, MARK_WORDS * 8) && (i >= h->top || seen[i] == 1));
      if (b->committed && !b->dirty) CHECK(all_zero(p, BLOCK));
    } else CHECK(i < h->top);
    if (b->kind == SMALL) {
      CHECK((b->tid ? b->cls >= CY_NCLASSES && b->cls < NCUR && b->slot % 16 == 0 && b->bare == (cy_types[b->tid].nptrs ? BARE : LEAF) : b->slot == slot_size(b->cls)) && b->nslots == BLOCK / b->slot && b->limit && b->limit <= b->nslots);
      for (u32 k = b->limit; k < BLOCK / 16; k++) if (m[k / 64] >> (k % 64) & 1) { CHECK(!"no marks beyond the limit"); break; }
      if (!b->dirty) CHECK(all_zero(p + (size_t)b->limit * b->slot, BLOCK - (size_t)b->limit * b->slot));
    } else if (b->kind == LARGE) {
      CHECK(b->dirty && b->big.n && b->big.size && i + b->big.n <= h->top && b->big.start + b->big.size <= (u64)b->big.n << BLOCK_SHIFT);
      for (u32 k = i + 1; k < i + b->big.n; k++) CHECK(h->blocks[k].kind == CONT && h->blocks[k].head == i && h->blocks[k].dirty);
    } else if (b->kind == CONT) CHECK(h->blocks[b->head].kind == LARGE && b->head < i && i < b->head + h->blocks[b->head].big.n);
    else if (b->kind == SPARE) CHECK(i == h->spare);
  }
  u32 taken = 0;
  for (u32 i = 0; i < h->ready; i++) taken += h->blocks[i].kind != FREE;
  CHECK(committed == h->committed && h->span == (u64)h->top << BLOCK_SHIFT);
  CHECK(taken == h->taken && taken <= h->high && h->high <= h->committed);
  CHECK(h->region != NIL || !h->nmoved);
  for (u32 c = 0; c < NCLASSES; c++) CHECK(h->last[c] == NIL || (h->last[c] < h->nmoved && h->moved[h->last[c]].cls == c));
  for (u32 c = 0; c < NCUR; c++) {
    if (cy_th.cur[c] == cy_th.end[c]) continue;
    Slot s;
    CHECK(locate(h, (u64)(uintptr_t)cy_th.cur[c], &s) && h->blocks[s.block].cls == c && at(h, s.off) == cy_th.cur[c]);
    CHECK(!(marks_of(h, s.block)[s.index / 64] >> (s.index % 64) & 1));
    CHECK(all_zero(cy_th.cur[c], (size_t)(cy_th.end[c] - cy_th.cur[c])));
  }
  free(seen);
}
#else
static void check_heap(void) {}
#endif

static size_t fuzz_size(u64* rng) {
  u64 k = rng_next(rng) % 100, x = rng_next(rng) >> 8;
  return k < 50 ? 16 + x % 300 : k < 75 ? 16 + x % 9000 : k < 85 ? 8000 + x % 26000 : k < 95 ? 30000 + x % 200000
         : k < 99 ? 65536 * (1 + x % 8) - x / 8 % 3 * 64 + x / 24 % 2 : 16 + x % (6 << 20);
}
static u8 fuzz_byte(u32 seed, size_t i) { return (u8)(seed * 31 + i * 7 + (i >> 8)); }
static bool fuzz_intact(const char* p, u32 seed, size_t n) {
  for (size_t i = 8; i < n; i++) if ((u8)p[i] != fuzz_byte(seed, i)) return false;
  return true;
}
static __attribute__((noinline)) void test_fuzz(u64 seed, int steps) {
  enum { N = 3000 };
  typedef struct Entry { uintptr_t where; size_t size; u32 seed; } Entry; /* `where` is inverted */
  Entry* e = calloc(N, sizeof *e);
  u64 rng = seed * 0x9E3779B97F4A7C15u | 1;
  root = cy_alloc(8 + 8 * N, T_PTRBUF);
  char** r = (char**)(void*)((char*)root + 8);
  for (int s = 0; s < steps; s++) {
    u32 i = (u32)(rng_next(&rng) % N);
    u64 op = rng_next(&rng) % 100;
    if (op < 55) {
      size_t n = fuzz_size(&rng);
      char* p = cy_alloc(n, CY_T_BYTES);
      size_t usable = cy_usable_size(p);
      CHECK(usable >= n && ((uintptr_t)p & 7) == 0 && !((CyObj*)(void*)p)->flags);
      for (size_t k = 8; k < usable; k++) if (p[k]) { CHECK(!"new memory is zero"); break; }
      for (size_t k = 8; k < n; k++) p[k] = (char)fuzz_byte((u32)s, k);
      r[i] = p; e[i] = (Entry){ ~(uintptr_t)p, n, (u32)s };
    } else if (op < 75 && r[i]) {
      size_t n = e[i].size, keep = 8 + rng_next(&rng) % (n - 7), want = rng_next(&rng) % 3 ? n + rng_next(&rng) % (n + 100) : fuzz_size(&rng);
      if (keep > want) keep = want;
      char *old = r[i], *p = cy_grow(old, keep, want);
      size_t usable = cy_usable_size(p);
      CHECK(usable >= want && ((CyObj*)(void*)p)->tid == CY_T_BYTES && fuzz_intact(p, e[i].seed, keep));
      for (size_t k = keep; k < usable; k++) if (p[k]) { CHECK(!"the tail is zero"); break; }
      CHECK(p == old || fuzz_intact(old, e[i].seed, n));
      for (size_t k = 8; k < want; k++) p[k] = (char)fuzz_byte(e[i].seed, k);
      r[i] = p; e[i].where = ~(uintptr_t)p; e[i].size = want;
    } else if (op < 92) r[i] = NULL;
    else if (op < 94) for (size_t k = 0; k < 2000; k++) cy_alloc(16 + k % 200, CY_T_BYTES);
    else if (r[i]) CHECK(~e[i].where == (uintptr_t)r[i] && fuzz_intact(r[i], e[i].seed, e[i].size));
    if (s % 4000 == 3999) { for (u32 k = 0; k < N; k++) if (rng_next(&rng) % 3) r[k] = NULL; cy_gc_collect(); }
    if (s % 97 == 0) check_heap();
  }
  for (u32 k = 0; k < N; k++) CHECK(!r[k] || fuzz_intact(r[k], e[k].seed, e[k].size));
  root = NULL;
  cy_gc_collect();
  check_heap();
  free(e);
}

/* ------------------------------------------------------------------ objects without a header, texts as values */

static bool fresh(const void* p, size_t n) { for (size_t i = 0; i < n; i++) if (((const char*)p)[i]) return false; return true; }
static uintptr_t make_dot(u64 id) {
  Dot* d = cy_alloc_bare(sizeof(Dot), 5, T_DOT);
  CHECK(fresh(d, sizeof *d) && !((uintptr_t)d & 15));
  d->id = id; d->twin = ~id;
  return (uintptr_t)d | (id % 16);
}
static TextVal make_text(u64 id) { /* long ones begin somewhere inside of their object */
  if (id % 3 == 0) return (TextVal){ ~id, (u64)1 << 63 | id };
  char* p = (char*)cy_alloc(8 + 64 + id % 90, CY_T_BYTES) + 8 + id % 40;
  for (int i = 0; i < 24; i++) p[i] = (char)(id + (u64)i);
  return (TextVal){ (uintptr_t)p, 24 };
}
static bool text_ok(TextVal t, u64 id) {
  if (id % 3 == 0) return t.a == ~id && t.b == ((u64)1 << 63 | id);
  for (int i = 0; i < 24; i++) if (((const char*)(uintptr_t)t.a)[i] != (char)(id + (u64)i)) return false;
  return true;
}
static uintptr_t make_bare(u64 id, int depth) {
  uintptr_t kid = depth && id % 5 ? make_bare(id * 7 + 1, depth - 1) : 0;
  Word* w = NULL;
  if (id % 4 != 2) {
    w = id % 2 ? cy_alloc(sizeof(Word), T_WORD) : cy_alloc16(sizeof(Word), T_WORD);
    CHECK(fresh((char*)w + 4, sizeof *w - 4) && !((uintptr_t)w & (id % 2 ? 7 : 15)));
    w->id = id;
    w->t = make_text(id);
    w->dot = make_dot(id + 9);
  }
  Bare* b = cy_alloc_bare(sizeof(Bare), 3, T_BARE);
  CHECK(fresh(b, sizeof *b) && !((uintptr_t)b & 15));
  *b = (Bare){ kid, w, id, ~id };
  return (uintptr_t)b | (id * 3 % 16);
}
static bool bare_ok(uintptr_t r, u64 id, int depth) {
  const Bare* b = (const Bare*)(r & ~(uintptr_t)15);
  if ((r & 15) != id * 3 % 16 || b->id != id || b->twin != ~id || (b->word != NULL) != (id % 4 != 2) || (b->kid != 0) != (depth && id % 5)) return false;
  if (b->word) {
    const Word* w = b->word;
    const Dot* d = (const Dot*)(w->dot & ~(uintptr_t)15);
    if (w->h.tid != T_WORD || w->id != id || !text_ok(w->t, id) || (w->dot & 15) != (id + 9) % 16 || d->id != id + 9 || d->twin != ~(id + 9)) return false;
  }
  return !b->kid || bare_ok(b->kid, id * 7 + 1, depth - 1);
}
static __attribute__((noinline)) void plant(Word** w, uintptr_t* d) { /* numbers that look like the addresses of large objects */
  *w = cy_alloc(sizeof(Word), T_WORD);
  (*w)->t = (TextVal){ (uintptr_t)cy_alloc(4 << 20, CY_T_BYTES) + 100, (u64)1 << 63 | 5 };
  *d = make_dot((uintptr_t)cy_alloc(4 << 20, CY_T_BYTES));
}
static __attribute__((noinline)) void test_formats(u64 seed, int rounds) {
  enum { N = 500 };
  u64 rng = seed * 0x9E3779B97F4A7C15u | 1, id[N] = { 0 }, tid[N] = { 0 };
  uintptr_t* r = (uintptr_t*)(void*)((char*)cy_alloc(8 + 8 * N, T_PTRBUF) + 8);
  TextVal* t = (TextVal*)(void*)((char*)cy_alloc(8 + 16 * N, T_TEXTBUF) + 8);
  for (int k = 0; k < rounds; k++) {
    u32 i = (u32)(rng_next(&rng) % N), j = (u32)(rng_next(&rng) % N);
    if (id[i]) CHECK(bare_ok(r[i], id[i], 4));
    if (tid[j]) CHECK(text_ok(t[j], tid[j]));
    if (k % 3) {
      id[i] = rng_next(&rng) >> 20; uintptr_t b = make_bare(id[i], 4); r[i] = b;
      tid[j] = rng_next(&rng) >> 20; TextVal x = make_text(tid[j]); t[j] = x;
    } else { /* the same as garbage of a region; what is older stays */
      CY_REGION(x, NCUR_TEST);
      cy_region_enter(&x.r, NULL, NCUR_TEST, NULL);
      uintptr_t b = 0;
      u64 last = 0;
      for (int n = (int)(rng_next(&rng) % 40); n-- > 0;) { last = rng_next(&rng) >> 20; b = make_bare(last, 4); }
      if (b) CHECK(bare_ok(b, last, 4));
      cy_region_leave(&x.r, NULL, NCUR_TEST, NULL);
    }
    if (k % 97 == 0) { collect_clean(); check_heap(); }
  }
  for (int i = 0; i < N; i++) { CHECK(!id[i] || bare_ok(r[i], id[i], 4)); CHECK(!tid[i] || text_ok(t[i], tid[i])); }
  uintptr_t old = make_bare(13, 4);
  const Bare* b = (const Bare*)(old & ~(uintptr_t)15);
  CHECK(cy_reaches(b, b->word) && cy_reaches(b, (const void*)(b->word->dot & ~(uintptr_t)15)) && !cy_reaches(b->word, b));
  CHECK(cy_words_reach(&old, sizeof old, b->word) && !cy_words_reach(&old, 0, b->word));
  Word* w;
  uintptr_t dot;
  /* A word that an earlier call left on the stack may point to where the large object lies now, and then it has to stay. It does not point to the
     places of the next ones, too: numbers that were taken for addresses would keep the objects every time. */
  bool dropped = false;
  for (int k = 0; k < 5 && !dropped; k++) {
    collect_clean();
    i64 before = cy_gc_live_bytes();
    plant(&w, &dot);
    collect_clean();
    const Dot* d = (const Dot*)(dot & ~(uintptr_t)15);
    CHECK(w->h.tid == T_WORD && w->t.b >> 63 && d->twin == ~d->id);
    dropped = cy_gc_live_bytes() < before + (4 << 20);
  }
  CHECK(dropped);
}

/* ------------------------------------------------------------------ regions */

/* Objects of a region, regions inside of it and collections at any time: what is older stays as it is, and new memory is zero. */
static char* region_object(u64* rng, u32 seed, size_t* size) {
  size_t n = rng_next(rng) % 4 ? 16 + rng_next(rng) % 200 : fuzz_size(rng);
  char* p = cy_alloc(n, CY_T_BYTES);
  for (size_t k = 8, usable = cy_usable_size(p); k < usable; k++) if (p[k]) { CHECK(!"new memory is zero"); break; }
  for (size_t k = 8; k < n; k++) p[k] = (char)fuzz_byte(seed, k);
  *size = n;
  return p;
}
static __attribute__((noinline)) void region(u64* rng, int depth) {
  if (rng_next(rng) % 4 == 0) { uintptr_t b = make_bare(rng_next(rng) >> 20, 3); CHECK(b); }
  enum { N = 40 };
  static const u8 few[] = { 0, 1, 2, 5, 14 };
  char* mine[N];
  size_t size[N];
  bool all = rng_next(rng) % 3, leave = rng_next(rng) % 8;
  int n = (int)(rng_next(rng) % N);
  CY_REGION(r, CY_NCLASSES);
  cy_region_enter(&r.r, all ? NULL : few, all ? CY_NCLASSES : sizeof few, NULL);
  for (int i = 0; i < n; i++) {
    u64 op = rng_next(rng) % 100;
    mine[i] = region_object(rng, (u32)i, &size[i]);
    if (op < 8 && depth < 4) region(rng, depth + 1);
    else if (op < 12) { /* longer than a run, so that the cursors move on to other blocks */
      size_t of = 16 + rng_next(rng) % 60;
      for (int k = 0; k < 2000; k++) cy_alloc(of, CY_T_BYTES);
    } else if (op < 13) cy_gc_collect();
    else if (op < 20 && size[i] > 100) { char* p = (op & 1 ? cy_grow_own : cy_grow)(mine[i], 8, size[i] * 2); /* nobody else knows the address */ for (size_t k = 8; k < size[i]; k++) p[k] = (char)fuzz_byte((u32)i, k); mine[i] = p; }
  }
  for (int i = 0; i < n; i++) if (!fuzz_intact(mine[i], (u32)i, size[i])) { CHECK(!"objects of a region"); break; }
  if (leave) cy_region_leave(&r.r, all ? NULL : few, all ? CY_NCLASSES : sizeof few, NULL);
}
enum { BIG = 200000 };
static char* big_bytes(int c) {
  char* p = cy_alloc(BIG, CY_T_BYTES);
  memset(p + 8, c, BIG - 8);
  return p;
}
static bool is_all(const char* p, int c) {
  for (int i = 8; i < BIG; i++) if (p[i] != (char)c) return false;
  return true;
}
/* The text that a region returns lies where another object of this region was before, which went back while the region was open. */
static __attribute__((noinline)) void test_result_in_used_block(void) {
  for (int k = 0; k < 20; k++) {
    CY_REGION(x, CY_NCLASSES);
    cy_region_enter(&x.r, NULL, CY_NCLASSES, NULL);
    for (int i = 0; i < k % 3 + 1; i++) cy_give_back(big_bytes(1));
    CyS s = CY_SL(big_bytes(5) + 8, BIG - 8);
    cy_region_leave_text(&s, &x.r, NULL, CY_NCLASSES, NULL);
    char* volatile others[4];
    for (int i = 0; i < 4; i++) others[i] = big_bytes(9);
    CHECK(is_all(CY_S_PTR(s) - 8, 5));
    CHECK(is_all(others[k % 4], 9));
  }
  check_heap();
}
/* Large objects of a place that nobody else knows: the old one goes back exactly when it was made for the place. */
static __attribute__((noinline)) void replaced_once(int what) {
  char* volatile place = NULL;
  const u64 before = cy_th.serial;
  char* volatile old = NULL;
  if (what == 1) old = big_bytes(3);
  const u64 since = what == 6 ? before : cy_th.serial;
  char* now = what == 1 ? old : big_bytes(3);
  if (what == 2) { fin_count = 0; ((Fin*)cy_alloc_final(sizeof(Fin), T_FIN))->id = 1; }
  if (what == 3) { CyHandler h; if (CY_TRY(h)) { cy_raise(CY_E_VALUE, NULL, "x"); } }
  if (what == 4) cy_regions_close();
  CHECK(!cy_replaced(place, now, what == 5 ? CY_SHARED : what == 7 ? CY_SURE : since));
  place = now;
  char* next = big_bytes(4);
  const bool alone = what == 0 || what >= 6;
  CHECK(cy_replaced(place, next, CY_SURE) == alone);
  place = next;
  if (alone) CHECK(cy_slot_size(now) == 0); /* its place is free */
  else { for (int i = 0; i < 5; i++) big_bytes(7); CHECK(is_all(now, 3)); }
  CHECK(is_all(place, 4));
  CHECK(!cy_replaced(place, place, CY_SURE) && is_all(place, 4)); /* the same object again */
  char* small = cy_alloc(48, CY_T_BYTES);
  small[47] = 1;
  CHECK(!cy_replaced(small, NULL, CY_SURE) && !cy_replaced(NULL, small, CY_SURE) && !cy_replaced(small, NULL, CY_SURE) && small[47] == 1);
}
/* The collector runs in the middle of a region: its large objects go back all the same at the end, but not the result, nor what is older, nor anything when
   somebody may have it who does not show in the program: a finalizer, the exception raised last, another fiber. */
static __attribute__((noinline)) void test_interrupted_region(void) {
  if (getenv("CY_GC_STRESS")) return;
  for (int k = 0; k < 24; k++) {
    char* volatile older = big_bytes(8);
    CY_REGION(x, CY_NCLASSES);
    cy_region_enter(&x.r, NULL, CY_NCLASSES, NULL);
    char* volatile first = big_bytes(1);
    if (k % 2) cy_gc_collect();
    CyS s = CY_SL(big_bytes(5) + 8, BIG - 8);
    const int what = k / 2 % 4;
    if (what == 1) ((Fin*)cy_alloc_final(sizeof(Fin), T_FIN))->id = 1;
    if (what == 2) { CyHandler h; if (CY_TRY(h)) { cy_raise(CY_E_VALUE, NULL, "x"); } }
    if (what == 3) cy_regions_close();
    cy_gc_collect();
    char* volatile last = big_bytes(2);
    cy_region_leave_text(&s, &x.r, NULL, CY_NCLASSES, NULL);
    if (what == 0) CHECK(cy_slot_size(first) == 0 && cy_slot_size(last) == 0);
    else CHECK(is_all(first, 1) && is_all(last, 2));
    for (int i = 0; i < 4; i++) big_bytes(9);
    CHECK(is_all(CY_S_PTR(s) - 8, 5) && is_all(older, 8));
    if (what) CHECK(is_all(first, 1) && is_all(last, 2));
    check_heap();
  }
}
static __attribute__((noinline)) void test_replaced(void) {
  for (int round = 0; round < 3; round++) for (int what = 0; what < 8; what++) { cy_gc_collect(); replaced_once(what); check_heap(); }
}
static __attribute__((noinline)) void test_regions(u64 seed, int rounds) {
  enum { N = 300 };
  u64 rng = seed * 0x9E3779B97F4A7C15u | 1;
  size_t size[N] = { 0 };
  char** r = (char**)(void*)((char*)cy_alloc(8 + 8 * N, T_PTRBUF) + 8); /* threads run this, too: no globals */
  for (int k = 0; k < rounds; k++) {
    region(&rng, 0);
    if (k % 7 == 0) check_heap();
    u32 i = (u32)(rng_next(&rng) % N);
    if (r[i]) CHECK(fuzz_intact(r[i], i, size[i]));
    r[i] = rng_next(&rng) % 4 ? region_object(&rng, i, &size[i]) : NULL;
  }
  for (u32 i = 0; i < N; i++) CHECK(!r[i] || fuzz_intact(r[i], i, size[i]));
  /* the same work again and again needs the same memory and no collection */
  cy_gc_collect();
  i64 gcs = cy_gc_count();
  const bool stress = getenv("CY_GC_STRESS") != NULL; /* then every allocation collects */
  for (int k = 0; k < (stress ? 5 : 3000); k++) {
    CY_REGION(x, CY_NCLASSES);
    static CySite site; /* it remembers what a region held that a collection interrupted */
    if (site.used) cy_region_ready();
    cy_region_enter(&x.r, NULL, CY_NCLASSES, &site);
    make_list(k % 100 ? 100 : stress ? 500 : 100000);
    memset((char*)cy_alloc(300000, CY_T_BYTES) + 8, 1, 1000);
    cy_region_leave(&x.r, NULL, CY_NCLASSES, &site);
  }
  CHECK(stress || cy_gc_count() - gcs < 5);
  check_heap();
  /* a region that is larger than what the collector waits for: the place learns that in two rounds, and then there is no collection inside of it */
  if (!stress) for (int k = 0; k < 6; k++) {
    CY_REGION(x, CY_NCLASSES);
    static CySite site;
    if (site.used) cy_region_ready();
    cy_region_enter(&x.r, NULL, CY_NCLASSES, &site);
    const i64 before = cy_gc_count();
    make_list(300000);
    if (k > 1 && !getenv("CY_GC_STRESS")) CHECK(cy_gc_count() == before && site.used > 0);
    cy_region_leave(&x.r, NULL, CY_NCLASSES, &site);
  }
  check_heap();
  /* a large object that is given back makes room for the next one, also when a collection has seen it */
  for (int k = 0; k < 20; k++) {
    char* volatile big = cy_alloc(1000000 + k * 1000, CY_T_BYTES);
    memset(big + 8, 7, 1000000);
    if (k % 3 == 0) cy_gc_collect();
    cy_give_back(big);
    if (k % 4 == 0) check_heap();
    char* small = cy_alloc(48, CY_T_BYTES);
    cy_give_back(small); /* nothing happens */
    small[47] = 1;
  }
  check_heap();
  test_result_in_used_block();
  test_replaced();
  test_interrupted_region();
  /* objects with finalizers keep a region open */
  fin_count = 0;
  CY_REGION(x, CY_NCLASSES);
  cy_region_enter(&x.r, NULL, CY_NCLASSES, NULL);
  Fin* volatile f = cy_alloc_final(sizeof(Fin), T_FIN);
  f->id = 1;
  cy_region_leave(&x.r, NULL, CY_NCLASSES, NULL);
  CHECK(cy_alloc(sizeof(Fin), CY_T_BYTES) != (void*)f && f->id == 1 && fin_count == 0);
}

/* ------------------------------------------------------------------ thread heaps */

#ifdef CY_MT
#ifdef _WIN32
static DWORD WINAPI worker(void* arg) {
#else
static void* worker(void* arg) {
#endif
  int base;
  cy_thread_init(&base);
  u64 seed = (u64)(uintptr_t)arg;
  test_graph(seed, 2000, 60000, true);
  test_grow();
  test_regions(seed, 60);
  test_formats(seed, 1000);
  Fin* f = cy_alloc_final(sizeof(Fin), T_LIST); /* no finalizer: must be ignored */
  f->id = 5;
  for (int i = 0; i < 200; i++) {
    root_list = NULL;
    Cons* c = make_list(30000);
    CHECK(list_length(c) == 30000);
    if (i % 50 == 0) drop_finals(10, T_FIN_NEW);
    if (i % 20 == 0) { /* a long list that grows beside others, step by step */
      char* p = cy_alloc(40000, CY_T_BYTES);
      for (size_t n = 40000; n < (size_t)(4 + i % 60) << 20; n += n / 2) {
        memset(p + 8, 7, n - 8);
        p = (i % 40 ? cy_grow_own : cy_grow)(p, n, n + n / 2);
        CHECK(p[8] == 7 && p[n - 1] == 7 && p[n] == 0);
        if (n % 3 == 0) make_list(20000);
      }
    }
    cy_heap_reset();
    CHECK(cy_gc_live_bytes() == 0);
    if (i % 50 == 0) check_heap();
  }
  test_graph(seed + 1, 500, 20000, true);
  cy_thread_destroy();
  return 0;
}
static void test_threads(void) {
  enum { N = 6 };
#ifdef _WIN32
  HANDLE t[N];
  for (int i = 0; i < N; i++) t[i] = CreateThread(NULL, 0, worker, (void*)(uintptr_t)(i + 100), 0, NULL);
  churn();
  for (int i = 0; i < N; i++) { WaitForSingleObject(t[i], INFINITE); CloseHandle(t[i]); }
#else
  pthread_t t[N];
  for (int i = 0; i < N; i++) pthread_create(&t[i], NULL, worker, (void*)(uintptr_t)(i + 100));
  churn();
  for (int i = 0; i < N; i++) pthread_join(t[i], NULL);
#endif
}
#endif

/* ------------------------------------------------------------------ crashes, run in a child process */

/* noipa: the reports are compared call by call, so there must be no clones */
static CY_NOIPA i64 parse(i64 n) {
  static const CyLoc loc = { "build/gc/sample.cyp", "parse", 3, 12 };
  if (n > 2) cy_fail_index(n, 3, &loc);
  return n + 1;
}
static CY_NOIPA i64 program(i64 n) { return parse(n) + 1; }
static CY_NOIPA i64 pong(i64 n);
static CY_NOIPA i64 ping(i64 n) { volatile i64 r = n ? pong(n - 1) : parse(7); return r + 1; }
static CY_NOIPA i64 pong(i64 n) { volatile i64 r = ping(n); return r + 2; }
static CY_NOIPA i64 deep(i64 n) { volatile i64 r = n ? deep(n - 1) : parse(9); return r + 1; }
static CY_NOIPA i64 left(i64 n, u32 s);
static CY_NOIPA i64 right(i64 n, u32 s) { s = s * 1103515245 + 12345; volatile i64 r = !n ? parse(8) : s >> 16 & 1 ? left(n - 1, s) : right(n - 1, s); return r + 1; }
static CY_NOIPA i64 left(i64 n, u32 s) { s = s * 1103515245 + 54321; volatile i64 r = !n ? parse(8) : s >> 16 & 1 ? right(n - 1, s) : left(n - 1, s); return r + 2; }
static CY_NOIPA i64 forever(i64 n) { volatile i64 r = n < 0 ? 1 : forever(n + 1); return r + 1; }
const CyFuncInfo cy_funcs[] = {
  { parse, "parse", "build/gc/sample.cyp", 2 }, { program, "main", "build/gc/sample.cyp", 20 }, { deep, "deep", "build/gc/sample.cyp", 30 },
  { forever, "forever", "build/gc/sample.cyp", 40 }, { ping, "ping", "build/gc/sample.cyp", 50 }, { pong, "pong", "build/gc/sample.cyp", 60 },
  { left, "left", "build/gc/sample.cyp", 70 }, { right, "right", "build/gc/sample.cyp", 80 },
};
const u32 cy_func_count = 8;

static void recorded(void) { /* what a --debug build does */
  static const CyLoc in_main = { "build/gc/sample.cyp", "main", 5, 1 }, in_loop = { "build/gc/sample.cyp", "loop", 6, 1 },
                     in_parse = { "build/gc/sample.cyp", "parse", 3, 12 };
  static CyFrame f[22];
  for (int i = 0; i < 22; i++) f[i] = (CyFrame){ i ? &f[i - 1] : NULL, "", i ? &in_loop : &in_main };
  f[1].at = NULL; /* has not reached a statement yet */
  f[21].at = &in_parse;
  cy_th.frames = &f[21];
  parse(5);
}

#ifdef _WIN32
static void limit_kb(size_t kb) { /* the system refuses to commit more than that */
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION l = { .ProcessMemoryLimit = kb << 10 };
  l.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_PROCESS_MEMORY;
  HANDLE job = CreateJobObjectW(NULL, NULL);
  CHECK(SetInformationJobObject(job, JobObjectExtendedLimitInformation, &l, sizeof l) && AssignProcessToJobObject(job, GetCurrentProcess()));
}
static void limit_memory(size_t mb) { limit_kb(mb << 10); }
#endif
static void crash_child(const char* what) {
  cy_out("before\n", 7); /* must be flushed by every kind of exit */
  volatile i64 n = 10;
  if (!strcmp(what, "index")) n = program(n);
  if (!strcmp(what, "deep")) n = deep(10000);
  if (!strcmp(what, "pingpong")) n = ping(500);
  if (!strcmp(what, "stack")) n = forever(n);
  if (!strcmp(what, "segv")) *(volatile int*)(uintptr_t)(n + 6) = 1;
  if (!strcmp(what, "random")) n = left(10000, 1);
  if (!strcmp(what, "recorded")) recorded();
  if (!strcmp(what, "stress")) {
    churn_length = 1000;
    test_graph(5, 50, 600, false); test_comb(30); test_register_roots(); test_exceptions(); drop_finals(40, T_FIN_NEW); test_fuzz(1, 40); test_regions(1, 10); test_formats(1, 60);
    if (failures) cy_exit(7);
  }
#ifdef _WIN32
  if (!strcmp(what, "commit")) {
    limit_memory(100);
    test_exhaustion();
    if (failures) cy_exit(7);
  }
  if (!strcmp(what, "large")) {
    const size_t kb = cy_argc > 3 ? (size_t)atoi(cy_argv[3]) : 102400;
    limit_kb(kb);
    test_large(kb);
    cy_exit(failures ? 7 : 0);
  }
  if (!strcmp(what, "uncaught")) { limit_memory(100); leak(64, 640, 1); }
  if (!strcmp(what, "starved")) {
    limit_memory(50);
    void* volatile p;
    for (size_t size = 1 << 20; size >= 64; size /= 2) do p = malloc(size); while (p);
    n = deep(20000);
  }
#endif
  if (!strcmp(what, "exit")) cy_exit(42);
  if (!strcmp(what, "args")) {
    for (int i = 1; i < cy_argc; i++) { cy_out("[", 1); cy_out(cy_argv[i], (i64)strlen(cy_argv[i])); cy_out("]", 1); }
    cy_out("\n", 1);
  }
}
/* Runs this program again and returns its exit status; stdout and stderr go to out. */
static int run_child(const char* args, char* out, size_t cap) {
  char cmd[600];
  fflush(stdout);
#ifdef _WIN32
  WCHAR w[600];
  snprintf(cmd, sizeof cmd, "\"\"%s\" %s 2>&1\"", cy_argv[0], args);
  MultiByteToWideChar(CP_UTF8, 0, cmd, -1, w, 600);
  FILE* f = _wpopen(w, L"rb");
  size_t n = fread(out, 1, cap - 1, f), k = 0;
  int code = _pclose(f);
  for (size_t i = 0; i < n; i++) if (out[i] != '\r') out[k++] = out[i];
  out[k] = 0;
  return code;
#else
  snprintf(cmd, sizeof cmd, "\"%s\" %s 2>&1", cy_argv[0], args);
  FILE* f = popen(cmd, "r");
  out[fread(out, 1, cap - 1, f)] = 0;
  return WEXITSTATUS(pclose(f));
#endif
}
/* A '#' in `want` stands for any number. */
static bool matches(const char* s, const char* want) {
  for (; *want; want++) {
    if (*want == '#') { if (*s < '0' || *s > '9') return false; while (*s >= '0' && *s <= '9') s++; }
    else if (*s++ != *want) return false;
  }
  return !*s;
}
static void expect(const char* args, int status, const char* want) {
  static char out[1 << 16];
  int code = run_child(args, out, sizeof out);
  if (code == status && matches(out, want)) return;
  failures++;
  printf("FAILED child %s: exit %d (want %d)\n--- got\n%s--- want\n%s---\n", args, code, status, out, want);
}
static void test_crashes(void) {
#ifdef _WIN32
  CreateDirectoryW(L"build", NULL); CreateDirectoryW(L"build/gc", NULL);
#else
  mkdir("build", 0777); mkdir("build/gc", 0777);
#endif
  FILE* f = fopen("build/gc/sample.cyp", "wb"); /* the reports show lines of the source */
  CHECK(f);
  if (!f) return;
  fprintf(f, "def one(): pass\r\ndef parse(n):\r\n\treturn \xD8\xB9\xE4\xB8\xAD[n]  \r\n");
  fclose(f);
#define TAIL "build/gc/sample.cyp:3:12:\n    return \xD8\xB9\xE4\xB8\xAD[n]  \n               ^\n"
  expect("crash index", 1, "before\nTraceback (most recent call last):\n  in main (build/gc/sample.cyp:20)\n  in parse (build/gc/sample.cyp:2)\n"
         TAIL "IndexError: list index out of range (index 10, length 3)\n");
  expect("crash deep", 1, "before\nTraceback (most recent call last):\n  in deep (build/gc/sample.cyp:30)\n  in deep (build/gc/sample.cyp:30)\n"
         "  in deep (build/gc/sample.cyp:30)\n  ... repeated 9998 more times\n  in parse (build/gc/sample.cyp:2)\n"
         TAIL "IndexError: list index out of range (index 9, length 3)\n");
#define PP "  in ping (build/gc/sample.cyp:50)\n  in pong (build/gc/sample.cyp:60)\n"
  expect("crash pingpong", 1, "before\nTraceback (most recent call last):\n" PP PP PP "  ... the last 2 calls repeated 497 more times\n"
         "  in ping (build/gc/sample.cyp:50)\n  in parse (build/gc/sample.cyp:2)\n" TAIL "IndexError: list index out of range (index 7, length 3)\n");
#define FF "  in forever (build/gc/sample.cyp:40)\n"
  expect("crash stack", 1, "before\nTraceback (most recent call last):\n" FF FF FF "  ... repeated # more times\n"
         "RecursionError: stack overflow\nhint: a function calls itself too deeply; check the condition that ends the recursion, or use a loop\n");
  static char out[1 << 16]; /* no cycle to collapse: only the two ends */
  CHECK(run_child("crash random", out, sizeof out) == 1 && strstr(out, " more calls\n") && strlen(out) < 8000 && strstr(out, "IndexError: list index out of range (index 8,"));
  expect("crash recorded", 1, "before\nTraceback (most recent call last):\n  in main (build/gc/sample.cyp:5)\n  in loop (build/gc/sample.cyp:6)\n"
         "  in loop (build/gc/sample.cyp:6)\n  in loop (build/gc/sample.cyp:6)\n  ... repeated 16 more times\n  in parse (build/gc/sample.cyp:3)\n"
         TAIL "IndexError: list index out of range (index 5, length 3)\n");
#ifdef _WIN32
  _putenv("CY_GC_STRESS=1");
#else
  setenv("CY_GC_STRESS", "1", 1);
#endif
  int code = run_child("crash stress", out, sizeof out);
  if (code) printf("%s", out);
  CHECK(code == 0);
#ifdef _WIN32
  _putenv("CY_GC_STRESS=");
  code = run_child("crash commit", out, sizeof out);
  if (code) printf("%s", out);
  CHECK(code == 0);
  for (int k = 0; k < 12; k++) {
    char args[40];
    snprintf(args, sizeof args, "crash large %d", 102400 - 192 * k);
    code = run_child(args, out, sizeof out);
    if (code) printf("%s", out);
    CHECK(code == 0);
  }
  code = run_child("crash uncaught", out, sizeof out);
  CHECK(code == 1 && strstr(out, "before\nTraceback (most recent call last):\nMemoryError: out of memory (allocating "));
  expect("crash starved", 1, "before\nMemoryError: out of memory (the stack cannot grow)\n");
#else
  unsetenv("CY_GC_STRESS");
#endif
  expect("crash segv", 3, "before\nfatal: internal error (access violation)\n");
  expect("crash exit", 42, "before\n");
#ifdef _WIN32
  expect("crash args \"a b\" c\\\\d \"q\\\"r\\\"\\\\\" \"\" \"x\"\"y\" \xD8\xB9", 0, "before\n[crash][args][a b][c\\\\d][q\"r\"\\][][x\"y][\xD8\xB9]\n");
#endif
}

/* ------------------------------------------------------------------ benchmarks */

typedef struct CTree { struct CTree *l, *r; } CTree;
static Tree* gc_tree(int d) {
  Tree* l = d ? gc_tree(d - 1) : NULL;
  Tree* r = d ? gc_tree(d - 1) : NULL;
  Tree* t = cy_alloc(sizeof(Tree), T_TREE);
  t->l = l; t->r = r;
  return t;
}
static i64 gc_check(const Tree* t) { return t->l ? 1 + gc_check(t->l) + gc_check(t->r) : 1; }
static CTree* c_tree(int d) {
  CTree* t = malloc(sizeof *t);
  t->l = d ? c_tree(d - 1) : NULL; t->r = d ? c_tree(d - 1) : NULL;
  return t;
}
static i64 c_check(const CTree* t) { return t->l ? 1 + c_check(t->l) + c_check(t->r) : 1; }
static void c_free(CTree* t) { if (t->l) { c_free(t->l); c_free(t->r); } free(t); }

static void bench(void) {
  enum { MAX = 20 };
  f64 t = now();
  i64 sum = 0, gcs = cy_gc_count();
  sum += gc_check(gc_tree(MAX + 1));
  Tree* keep = gc_tree(MAX);
  for (int d = 4; d <= MAX; d += 4)
    for (i64 n = (i64)1 << (MAX - d + 4); n > 0; n--) sum += gc_check(gc_tree(d));
  sum += gc_check(keep);
  f64 gc = now() - t;
  printf("binary trees (depth %d): gc %.3f s, %lld collections, peak %.0f MB\n", MAX, gc, (long long)(cy_gc_count() - gcs), memory_mb(true));
  keep = NULL;
  t = now();
  i64 sum2 = 0;
  CTree* c = c_tree(MAX + 1); sum2 += c_check(c); c_free(c);
  CTree* ckeep = c_tree(MAX);
  for (int d = 4; d <= MAX; d += 4)
    for (i64 n = (i64)1 << (MAX - d + 4); n > 0; n--) { c = c_tree(d); sum2 += c_check(c); c_free(c); }
  sum2 += c_check(ckeep); c_free(ckeep);
  printf("binary trees (depth %d): malloc/free %.3f s\n", MAX, now() - t);
  CHECK(sum == sum2);

  for (size_t size = 16; size <= 65536; size *= 4) {
    i64 n = (i64)(((size_t)4 << 30) / (size + 48));
    t = now();
    for (i64 i = 0; i < n; i++) { char* p = cy_alloc(size, CY_T_BYTES); __asm__("" : : "r"(p) : "memory"); }
    f64 a = now() - t;
    t = now();
    for (i64 i = 0; i < n; i++) { char* p = malloc(size); __asm__("" : : "r"(p) : "memory"); free(p); }
    printf("garbage of %5zu bytes: gc %6.1f ns, malloc+free %6.1f ns\n", size, a / (f64)n * 1e9, (now() - t) / (f64)n * 1e9);
  }

  t = now();
  i64 *v = NULL, len = 0, cap = 0;
  for (i64 i = 0; i < 100000000; i++) {
    if (len == cap) {
      char* p = v ? cy_grow((char*)v - 8, 8 + (size_t)len * 8, 8 + (size_t)cap * 16) : cy_alloc(72, CY_T_BYTES);
      cap = (i64)(cy_usable_size(p) - 8) / 8;
      v = (i64*)(void*)(p + 8);
    }
    v[len++] = i;
  }
  printf("append 100M integers: %.3f s\n", now() - t);
  v = NULL;

  root = NULL;
  cy_gc_collect();
  root = gc_tree(22);
  t = now();
  for (int i = 0; i < 3; i++) cy_gc_collect();
  f64 m = (now() - t) / 3;
  printf("mark a tree of 8.4M objects: %.1f ms, %.1f ns per object\n", m * 1e3, m / 8388607 * 1e9);
  root = NULL;
}

static void list50m(void) {
  f64 t = now();
  root = make_list(50000000);
  printf("built in %.2f s, %lld collections\n", now() - t, (long long)cy_gc_count());
  t = now();
  cy_gc_collect();
  printf("marked in %.2f s\n", now() - t);
  CHECK(list_length(root) == 50000000);
}

#define RUN(call) do { f64 t0 = now(); call; printf("%-34s %6.2f s\n", #call, now() - t0); fflush(stdout); } while (0)

void cy_user_main(void) {
  if (cy_argc > 2 && !strcmp(cy_argv[1], "crash")) { crash_child(cy_argv[2]); return; }
  if (cy_argc > 1 && !strcmp(cy_argv[1], "bench")) { bench(); return; }
  if (cy_argc > 1 && !strcmp(cy_argv[1], "list50m")) { list50m(); return; }
  if (cy_argc > 2 && !strcmp(cy_argv[1], "fuzz")) {
    for (int i = 1; i <= atoi(cy_argv[2]); i++) { test_fuzz((u64)i, 20000); test_regions((u64)i, 200); test_formats((u64)i, 20000); }
    printf("%d failures\n", failures);
    return;
  }
  if (cy_argc > 1 && !strcmp(cy_argv[1], "oom")) { test_full_heap(); printf("%d failures\n", failures); return; }
  RUN(test_graph(1, 1000, 30000, true));
  RUN(test_graph(2, 20000, 200000, true));
  RUN(test_long_list(5000000));
  RUN(test_comb(100000));
  RUN(test_big_arrays());
  RUN(test_long_lists());
  RUN(test_rounds());
  RUN(test_cycles());
  RUN(test_interior());
  RUN(test_dead_slots());
  RUN(test_region_leftovers());
  RUN(test_region_chain());
  RUN(test_region_exceptions());
  RUN(test_region_older_text());
  RUN(test_sweep());
  RUN(test_last_exception());
  RUN(test_overflow_leaves());
  RUN(test_register_roots());
  RUN(test_grow());
  RUN(test_reuse());
  RUN(test_give_back());
  RUN(test_finalizers());
  RUN(test_nasty_finalizers());
  RUN(test_external_memory());
  RUN(test_exceptions());
  RUN(test_texts());
  RUN(test_memory_error());
#ifdef CY_MT
  RUN(test_threads());
#endif
  RUN(test_graph(3, 5000, 60000, true));
  RUN(test_fuzz(1, 20000));
  RUN(test_regions(1, 600));
  RUN(test_formats(1, 30000));
  RUN(test_crashes());
  printf(failures ? "%d FAILURES\n" : "all gc tests passed\n", failures);
  if (failures) cy_exit(1);
}
