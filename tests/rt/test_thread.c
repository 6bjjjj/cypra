/* Tests and measurements of runtime/thread.c. Build and run:
     gcc -std=gnu17 -O2 -DCY_MT -Iruntime tests/rt/test_thread.c runtime/{thread,os,gc,str}.c -o test_thread && ./test_thread
   Arguments: `quick` leaves the measurements out, `stress N` repeats the stress tests N times. Other builds:
     -DCY_GC_STRESS  collects before every allocation of os.c and thread.c; runs only the tests of nasty cases
     '-DMAIN_HEAP=((u64)256<<20)' '-DTHREAD_HEAP=((u64)64<<20)' '-DMARK_STACK_ENTRIES(n)=((n)*1024)'  adds what happens when memory runs out */
#include "internal.h"
#include <stdio.h>
#include <stdlib.h>

i64 cys_time_ns(void); void cys_sleep(f64); void cys_remove(CyS);
i64 cys_run(CyListStr*, CyS); i64 cys_run_code(i64); CyR cys_run_out(i64); CyR cys_run_err(i64); void cys_run_free(i64);
i64 cys_tcp_connect(CyS, i64, f64); i64 cys_tcp_listen(CyS, i64, i64); i64 cys_tcp_accept(i64); void cys_tcp_send(i64, CyListU8*);
CyListU8* cys_tcp_recv(i64, i64); void cys_tcp_close(i64); i64 cys_tcp_port(i64);
#define LEN(s) cy_s_size(s)
#define DATA(s) CY_S_DATA(s)
#define cys_run_out(...) cy_s(cys_run_out(__VA_ARGS__))
#define cys_run_err(...) cy_s(cys_run_err(__VA_ARGS__))

/* ---- what the compiler would emit */
typedef struct BoxI { CyObj h; i64 v; } BoxI;
typedef struct BoxP { CyObj h; void* p; } BoxP;                    /* a box around any reference */
typedef struct BoxS { CyObj h; CyS s; } BoxS;
typedef struct Triple { CyObj h; f64 a, b, c; } Triple;            /* 24 bytes of payload, no references */
typedef struct Node { CyObj h; struct Node *left, *right; CyS name; i64 value; } Node;
typedef struct ListI { CY_LIST_FIELDS(i64) } ListI;
typedef struct Refs { CY_LIST_FIELDS(void*) } Refs;
typedef struct Item { f64 weight; CyS name; Node* node; } Item; /* a struct stored inline in a list */
typedef struct ListItem { CY_LIST_FIELDS(Item) } ListItem;
typedef struct MyError { CyObj h; CyS message; const CyLoc* loc; CyS detail; i64 code; void* extra; } MyError; /* the first fields are those of CyExc */
typedef struct EntSI CY_DICT_ENTRY(CyS, i64) EntSI;
typedef struct DictSI { CY_DICT_FIELDS(EntSI) } DictSI;

enum { T_EXC = CY_T_USER, T_BOXI = T_EXC + CY_E_COUNT, T_BOXP, T_BOXS, T_REFS, T_TRIPLE, T_NODE, T_LISTI, T_BUFI, T_LISTITEM, T_BUFITEM, T_MYERROR,
       T_DICT, T_ENTS };
#define E(k) (T_EXC + CY_E_##k)
typedef struct CyExit { CyExc base; i64 code, kind; } CyExit; /* SystemExit in std/prelude.cyp: _status, _kind */
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[2] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1 }, box_ptrs[1] = { offsetof(BoxP, p) }, boxs_ptrs[1] = { offsetof(BoxS, s) + 1 };
static const u32 node_ptrs[3] = { offsetof(Node, left), offsetof(Node, right), offsetof(Node, name) + 1 };
static const u32 item_ptrs[2] = { offsetof(Item, node), offsetof(Item, name) + 1 };
static const u32 my_ptrs[3] = { offsetof(MyError, extra), offsetof(MyError, message) + 1, offsetof(MyError, detail) + 1 };
static const u32 dict_ptrs[2] = { offsetof(DictSI, ents), offsetof(DictSI, index) }, ent_ptrs[1] = { offsetof(EntSI, key) + 1 };
#define EXC(name, parent) { name, CY_RECORD, sizeof(CyExc), 2, exc_ptrs, parent, 0, 0 }
const CyType cy_types[] = { CY_BUILTIN_TYPES,
  EXC("Exception", 0), EXC("ValueError", E(EXCEPTION)), EXC("IndexError", E(EXCEPTION)), EXC("KeyError", E(EXCEPTION)),
  EXC("TypeError", E(EXCEPTION)), EXC("ZeroDivisionError", E(EXCEPTION)), EXC("OverflowError", E(EXCEPTION)),
  EXC("NoneError", E(EXCEPTION)), EXC("OSError", E(EXCEPTION)), EXC("FileNotFoundError", E(OS)), EXC("RuntimeError", E(EXCEPTION)),
  EXC("AssertionError", E(EXCEPTION)), EXC("MemoryError", E(EXCEPTION)), EXC("EOFError", E(EXCEPTION)), EXC("StopIteration", E(EXCEPTION)),
  { "SystemExit", CY_RECORD, sizeof(CyExit), 2, exc_ptrs, E(EXCEPTION), 0, 0 },
  EXC("NameError", E(EXCEPTION)), EXC("UnboundLocalError", E(NAME)), EXC("AttributeError", E(EXCEPTION)),
  EXC("PermissionError", E(OS)), EXC("FileExistsError", E(OS)), EXC("IsADirectoryError", E(OS)), EXC("NotADirectoryError", E(OS)),
  EXC("ConnectionRefusedError", E(OS)), EXC("ConnectionResetError", E(OS)), EXC("BrokenPipeError", E(OS)), EXC("TimeoutError", E(OS)),
  EXC("UnicodeDecodeError", E(VALUE)), EXC("KeyboardInterrupt", 0),
  { "box[int]", CY_LEAF, sizeof(BoxI), 0, 0, 0, 0, 0 }, { "box", CY_RECORD, sizeof(BoxP), 1, box_ptrs, 0, 0, 0 },
  { "box[str]", CY_RECORD, sizeof(BoxS), 1, boxs_ptrs, 0, 0, 0 }, { "list of references", CY_RECORD, sizeof(Refs), 1, cy_list_ptrs, 0, 0, 0 },
  { "Triple", CY_LEAF, sizeof(Triple), 0, 0, 0, 0, 0 }, { "Node", CY_RECORD, sizeof(Node), 3, node_ptrs, 0, 0, 0 },
  { "list[int]", CY_RECORD, sizeof(ListI), 1, cy_list_ptrs, 0, 0, 0 }, { "buf[int]", CY_LEAF, 8, 0, 0, 0, 0, 0 },
  { "list[Item]", CY_RECORD, sizeof(ListItem), 1, cy_list_ptrs, 0, 0, 0 }, { "buf[Item]", CY_ARRAY, sizeof(Item), 2, item_ptrs, 0, 0, 0 },
  { "MyError", CY_RECORD, sizeof(MyError), 3, my_ptrs, E(VALUE), 0, 0 },
  { "dict[str, int]", CY_RECORD, sizeof(DictSI), 2, dict_ptrs, 0, 0, 0 }, { "entries", CY_ARRAY, sizeof(EntSI), 1, ent_ptrs, 0, 0, 0 } };
const u32 cy_type_count = sizeof cy_types / sizeof *cy_types;
const u32 cy_exc_tid[CY_E_COUNT] = { E(EXCEPTION), E(VALUE), E(INDEX), E(KEY), E(TYPE), E(ZERODIV), E(OVERFLOW), E(NONE), E(OS),
                                     E(FILENOTFOUND), E(RUNTIME), E(ASSERT), E(MEMORY), E(EOF), E(STOPITER), E(EXIT), E(NAME), E(UNBOUND), E(ATTRIBUTE),
                                     E(PERMISSION), E(EXISTS), E(ISDIR), E(NOTDIR), E(REFUSED), E(RESET), E(PIPE), E(TIMEOUT), E(UNICODE), E(INTERRUPT) };
_Static_assert(CY_E_COUNT == 29, "a new kind of error needs a row in both tables");
void** const cy_globals[] = { NULL };
const u32 cy_global_count = 0;
const CyFuncInfo cy_funcs[] = { { 0 } };
const u32 cy_func_count = 0;

#define L ListI
#define T i64
#define L_TID T_LISTI
#define B_TID T_BUFI
#define L_HASPTR 0
#include "list.h"
#define L ListItem
#define T Item
#define L_TID T_LISTITEM
#define B_TID T_BUFITEM
#define L_HASPTR 1
#include "list.h"
#define L Refs
#define T void*
#define L_TID T_REFS
#define B_TID CY_T_PTRS
#define L_HASPTR 1
#include "list.h"
#define L CyListStr
#define T CyS
#define L_TID CY_T_LIST_STR
#define B_TID CY_T_BUF_STR
#define L_HASPTR 1
#include "list.h"
#undef E /* a parameter of dict.h */
#define D DictSI
#define E EntSI
#define K CyS
#define V i64
#define D_TID T_DICT
#define E_TID T_ENTS
#define K_HASH(k) cy_str_hash(k)
#define K_EQ(a, b) cy_str_eq(a, b)
#define K_REPR(sb, k) cy_sb_repr(sb, k)
#include "dict.h"
#undef E
#define E(k) (T_EXC + CY_E_##k)

/* ---- helpers */
static int checks, failures;
#define CHECK(c) do { __atomic_add_fetch(&checks, 1, __ATOMIC_RELAXED); if (!(c)) { __atomic_add_fetch(&failures, 1, __ATOMIC_RELAXED); \
  fprintf(stderr, "FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)
#define RAISES(kind, text, stmt) do { CyHandler h_; if (CY_TRY(h_)) { stmt; CY_POP(h_); CHECK(!"no exception from " #stmt); } \
  else { CHECK(h_.exc->h.tid == E(kind)); CHECK(eq(h_.exc->message, text)); \
         if (!eq(h_.exc->message, text)) fprintf(stderr, "  got %.*s\n", (int)cy_s_size(h_.exc->message), CY_S_DATA(h_.exc->message)); } } while (0)
static CyS S(const char* z) { return cy_str_z(z); }
static bool eq(CyS s, const char* z) { return cy_s_has(s) && LEN(s) == (i64)strlen(z) && !memcmp(DATA(s), z, (size_t)LEN(s)); }
static CyObj* box(i64 v) { BoxI* b = cy_alloc(sizeof(BoxI), T_BOXI); b->v = v; return &b->h; }
static CyObj* boxp(void* p) { BoxP* b = cy_alloc(sizeof(BoxP), T_BOXP); b->p = p; return &b->h; }
static i64 unbox(CyObj* o) { return ((BoxI*)o)->v; }
#define UNBOXP(T, o) ((T*)((BoxP*)(o))->p)
static CyS num(i64 i) { CySB sb; cy_sb_init(&sb); cy_sb_lit(&sb, "item ", 5); cy_sb_i64(&sb, i); if (i % 5 == 0 && i >= 100) cy_sb_lit(&sb, ", more than sixteen bytes", 25); return cy_sb_finish(&sb); }
static Node* node(Node* l, Node* r, CyS name, i64 v) {
  Node* n = cy_alloc(sizeof(Node), T_NODE);
  n->left = l; n->right = r; n->name = name; n->value = v;
  return n;
}
static f64 now(void) { return (f64)cys_time_ns() / 1e9; }
static void churn(int n) { for (int i = 0; i < n; i++) *(void* volatile*)&(void*){ NULL } = cy_alloc(16 + (size_t)(i % 50) * 40, CY_T_BYTES); }
static void* trip(void* p) { return cy_unpack(cy_pack(p)); }
static CyObj* boxs(CyS s) { BoxS* b = cy_alloc(sizeof(BoxS), T_BOXS); b->s = s; return &b->h; }
#define UNBOXS(o) (((BoxS*)(o))->s)
static bool same_words(CyS a, CyS b) { return a.a == b.a && a.b == b.b; }
static CyS trips(CyS s) { return UNBOXS(trip(boxs(s))); }
#define hello CY_S_LIT("hello, a constant")

/* ---- parcels */
static void test_parcels(void) {
  CHECK(trip(NULL) == NULL);
  CyObj* b = box(42);
  CyObj* c = trip(b);
  CHECK(c != b && c->tid == T_BOXI && unbox(c) == 42);
  CHECK(same_words(trips(hello), hello)); /* static texts are shared */

  /* strings: inline, long, slice of a long one, slice of a literal, with everything computed or not */
  CyS big = cy_str_repeat(S("0123456789"), 500, NULL);
  CyS forms[] = { S("short"), big, cy_str_slice(big, 100, 1100, 1, 3, NULL), cy_str_slice(hello, 1, 3, 1, 3, NULL), cy_str_slice(hello, 1, 17, 1, 3, NULL),
                     cy_str_concat(cy_str_concat(big, S("a")), S("b")), S(""), cy_str_new("", 0), S("\xD8\xB9\xD8\xB1\xD8\xA8") };
  for (size_t i = 0; i < sizeof forms / sizeof *forms; i++) {
    CyS s = trips(forms[i]);
    CHECK(cy_str_eq(s, forms[i]) && cy_str_len(s) == cy_str_len(forms[i]) && cy_str_hash(s) == cy_str_hash(forms[i]));
    s = trips(s);
    CHECK(cy_str_eq(s, forms[i]) && !strcmp(cy_cstr(s), cy_cstr(forms[i])));
    s = cy_str_concat(s, S("tail"));
    CHECK(cy_str_endswith(s, S("tail")) && LEN(s) == LEN(forms[i]) + 4);
  }

  /* sharing and cycles */
  Node* n = node(NULL, NULL, S("root, more than sixteen bytes"), 1);
  n->left = n;
  n->right = node(n, NULL, n->name, 2);
  Node* m = trip(n);
  CHECK(m != n && m->left == m && m->right->left == m && same_words(m->right->name, m->name) && eq(m->name, "root, more than sixteen bytes") && m->right->value == 2);
  CyListStr* l = CyListStr_new(0);
  for (int i = 0; i < 1000; i++) CyListStr_push(l, i % 2 ? l->data[i - 1] : i % 3 ? num(i) : hello);
  CyListStr* k = trip(l);
  CHECK(CY_LEN(k) == 1000 && same_words(k->data[1], hello) && k->data[200].a == k->data[201].a && k->data[200].a != l->data[200].a && same_words(k->data[2], l->data[2]));
  bool same = true;
  for (int i = 0; i < 1000; i++) same &= cy_str_eq(l->data[i], k->data[i]);
  CHECK(same);
  CyListStr_push(k, S("more"));
  CHECK(CY_LEN((CyListStr*)trip(k)) == 1001);

  /* buffers of structs with references, and dicts, whose second pointer leads into a byte buffer */
  ListItem* items = ListItem_new(0);
  for (int i = 0; i < 100; i++) ListItem_push(items, (Item){ i, i % 7 ? num(i) : CY_S_NONE, i % 2 ? n : NULL });
  items = trip(items);
  CHECK(CY_LEN(items) == 100 && items->data[99].weight == 99 && !cy_s_has(items->data[0].name) && eq(items->data[99].name, "item 99"));
  CHECK(items->data[1].node == items->data[99].node && items->data[1].node->left == items->data[1].node);
  DictSI* d = DictSI_new(0);
  CHECK(((DictSI*)trip(d))->count == 0);
  for (int i = 0; i < 5000; i++) DictSI_set(d, num(i), i);
  for (int i = 0; i < 5000; i += 3) DictSI_del(d, num(i));
  d = trip(d);
  same = d->count == 5000 - 1667;
  for (int i = 0; i < 5000; i++) { i64* v = DictSI_find(d, num(i)); same &= i % 3 ? v && *v == i : !v; }
  CHECK(same);
  DictSI_set(d, S("new"), 1);
  CHECK(DictSI_get(d, S("new"), NULL) == 1);

  /* long chain: no recursion; collections while it is unpacked */
  Node* chain = NULL;
  enum { LONG = 300000 };
  for (int i = 0; i < LONG; i++) chain = node(chain, NULL, i % 10 ? hello : num(i), i);
  i64 before = cy_gc_count();
  for (int r = 0; r < 4; r++) { chain = trip(chain); churn(100000); }
  cy_gc_collect();
  CHECK(cy_gc_count() > before);
  i64 len = 0;
  same = true;
  for (Node* x = chain; x; x = x->left, len++) same &= x->value == LONG - 1 - len && (x->value % 10 ? same_words(x->name, hello) : cy_str_eq(x->name, num(x->value)));
  CHECK(len == LONG && same);

  /* spare capacity is kept but does not grow with every trip */
  static const int sizes[] = { 1, 5, 100, 254, 255, 256, 270, 500, 1000, 1100, 3000, 5000, 9000, 100000 };
  for (size_t i = 0; i < sizeof sizes / sizeof *sizes; i++) {
    ListI* a = ListI_new(0);
    for (int j = 0; j < sizes[i]; j++) ListI_push(a, j + 1);
    i64 cap = CY_CAP(a);
    size_t usable = cy_usable_size((char*)a->data - 8);
    for (int r = 0; r < 20; r++) a = trip(a);
    CHECK(CY_CAP(a) == cap && cy_usable_size((char*)a->data - 8) == usable && (size_t)cap * 8 + 8 <= usable);
    while (CY_LEN(a) < cap) { same &= a->data[CY_LEN(a)] == 0; ListI_push(a, 7); }
    CHECK(same && a->data[sizes[i] - 1] == sizes[i]);
  }

  /* what cannot travel */
  CyS path = S("test_thread.tmp");
  CyFile* f = cy_open(path, S("w"), 0, NULL);
  RAISES(VALUE, "a File cannot be sent to another thread", cy_pack(&f->h));
  l = CyListStr_new(0);
  for (int i = 0; i < 1000; i++) CyListStr_push(l, num(i));
  Node* volatile bad = node(node((Node*)l, NULL, CY_S_NONE, 0), (Node*)f, CY_S_NONE, 0);
  RAISES(VALUE, "a File cannot be sent to another thread", cy_pack(&bad->h));
  cy_file_close(f);
  cys_remove(path);
}

/* ---- tasks */
static const CyLoc loc_a = { "a.cyp", "f", 12, 3 };
static CyObj* t_double(CyObj* a) { return box(unbox(a) * 2); }
static CyObj* t_none(CyObj* a) { return NULL; }
static CyObj* t_raise(CyObj* a) {
  if (a) { MyError* e = cy_alloc(sizeof(MyError), T_MYERROR); e->message = num(unbox(a)); e->code = 99; e->extra = boxs(num(7)); cy_throw((CyExc*)e, &loc_a); }
  cy_raise(CY_E_KEY, &loc_a, "no %d", 5);
}
static CyObj* t_file(CyObj* a) { return &cy_open(S("test_thread.tmp"), S("w"), 0, NULL)->h; }
static CyObj* t_raise_file(CyObj* a) {
  MyError* e = cy_alloc(sizeof(MyError), T_MYERROR);
  e->message = S("x");
  e->extra = cy_open(S("test_thread.tmp"), S("w"), 0, NULL);
  cy_throw((CyExc*)e, &loc_a);
}
static CyObj* t_memory(CyObj* a) { cy_alloc((size_t)1 << 50, CY_T_BYTES); return NULL; }
static CyObj* t_join(CyObj* a) { return cy_task_join(UNBOXP(CyTask, a), NULL); }
static CyObj* t_fib(CyObj* a) {
  i64 n = unbox(a);
  if (n < 2) return box(n);
  CyTask *x = cy_spawn(t_fib, box(n - 1)), *y = cy_spawn(t_fib, box(n - 2));
  return box(unbox(cy_task_join(x, NULL)) + unbox(cy_task_join(y, NULL)));
}
static CyObj* t_build(CyObj* a) { /* garbage, collections and a list as the result */
  ListI* l = ListI_new(0);
  for (i64 i = 0; i < unbox(a); i++) { ListI_push(l, i); if (i % 16 == 0) num(i); }
  return &l->h;
}
static CyObj* t_write(CyObj* a) { cy_file_write(cy_open(S("test_thread.tmp"), S("w"), 0, NULL), S("left open"), NULL); return NULL; }
static CyObj* t_wait(CyObj* a) { cys_sleep((f64)unbox(a) / 1e3); return NULL; }

static void test_tasks(void) {
  CHECK(unbox(cy_task_join(cy_spawn(t_double, box(21)), NULL)) == 42);
  CHECK(cy_task_join(cy_spawn(t_none, NULL), NULL) == NULL);
  CyTask* t = cy_spawn(t_build, box(100000));
  ListI *a = (ListI*)cy_task_join(t, NULL), *b = (ListI*)cy_task_join(t, NULL);
  CHECK(a != b && CY_LEN(a) == 100000 && ListI_new(0) && b->data[99999] == 99999 && cy_task_done(t));
  for (int i = 0; i < 2; i++) { /* raises again at every join, with everything that belongs to the exception */
    CyHandler h;
    static CyTask* failed;
    if (!i) failed = cy_spawn(t_raise, box(3));
    if (CY_TRY(h)) { cy_task_join(failed, NULL); CY_POP(h); CHECK(!"no exception"); }
    else {
      MyError* e = (MyError*)h.exc;
      CHECK(e->h.tid == T_MYERROR && eq(e->message, "item 3") && e->code == 99 && eq(UNBOXS(e->extra), "item 7") && e->loc == &loc_a);
    }
    *(void* volatile*)&failed = failed;
    churn(10);
  }
  RAISES(KEY, "no 5", cy_task_join(cy_spawn(t_raise, NULL), NULL));
  RAISES(VALUE, "a File cannot be sent to another thread", cy_task_join(cy_spawn(t_file, NULL), NULL));
  RAISES(VALUE, "a File cannot be sent to another thread", cy_task_join(cy_spawn(t_raise_file, NULL), NULL));
  RAISES(MEMORY, "out of memory (allocating 1125899906842624 bytes)", cy_task_join(cy_spawn(t_memory, NULL), NULL));
  t = cy_spawn(t_double, box(4)); /* a task joined by another task and by its owner */
  CHECK(unbox(cy_task_join(cy_spawn(t_join, boxp(t)), NULL)) == 8 && unbox(cy_task_join(t, NULL)) == 8);
  CHECK(unbox(cy_task_join(cy_spawn(t_fib, box(11)), NULL)) == 89);
  cy_task_join(cy_spawn(t_write, NULL), NULL); /* files left open are closed when the task has ended */
  CyFile* f = cy_open(S("test_thread.tmp"), S("r"), 0, NULL);
  CHECK(eq(cy_file_read(f, -1, NULL), "left open"));
  cy_file_close(f);
  cys_remove(S("test_thread.tmp"));
  t = cy_spawn(t_wait, box(50));
  CHECK(!cy_task_done(t));
  cy_task_join(t, NULL);
}

/* ---- channels */
typedef struct Pair { CyChan *in, *out; } Pair;
static CyObj* chans(CyChan* in, CyChan* out) { return &node((Node*)in, (Node*)out, CY_S_NONE, 0)->h; }
#define IN(a) ((CyChan*)((Node*)(a))->left)
#define OUT(a) ((CyChan*)((Node*)(a))->right)
static CyObj* t_echo(CyObj* a) { for (CyObj* x; (x = cy_chan_recv(IN(a)));) cy_chan_send(OUT(a), x, NULL); cy_chan_close(OUT(a)); return NULL; }
static CyObj* t_sum(CyObj* a) { i64 s = 0; for (CyObj* x; (x = cy_chan_recv(IN(a)));) s += unbox(x); return box(s); }
static CyObj* t_produce(CyObj* a) { for (i64 i = 1; i <= 20000; i++) cy_chan_send(OUT(a), box(i), NULL); return NULL; }
static CyObj* t_send_one(CyObj* a) { cy_chan_send(OUT(a), box(1), &loc_a); return NULL; }
static CyObj* t_recv_one(CyObj* a) { return cy_chan_recv(IN(a)); }

static void test_channels(void) {
  for (i64 cap = 0; cap <= 100; cap += cap ? 33 : 1) { /* order and content, small and large messages */
    CyChan *to = cy_chan_new(cap, NULL), *from = cy_chan_new(cap, NULL);
    CyTask* t = cy_spawn(t_echo, chans(to, from));
    bool ok = true;
    for (i64 i = 0; i < 2000; i++) {
      CyObj* m = i % 3 == 0 ? box(i) : i % 3 == 1 ? boxs(i % 2 ? num(i) : cy_str_new("short", 5)) : cy_alloc(sizeof(Triple), T_TRIPLE);
      if (i % 3 == 2) ((Triple*)m)->c = (f64)i;
      cy_chan_send(to, m, NULL);
      m = cy_chan_recv(from);
      ok &= i % 3 == 0 ? unbox(m) == i : i % 3 == 1 ? cy_str_eq(UNBOXS(m), i % 2 ? num(i) : cy_str_new("short", 5)) : ((Triple*)m)->c == (f64)i;
    }
    CHECK(ok);
    cy_chan_close(to);
    CHECK(cy_chan_recv(from) == NULL && cy_chan_recv(from) == NULL);
    cy_task_join(t, NULL);
  }
  CyChan* c = cy_chan_new(3, NULL);
  for (i64 i = 0; i < 3; i++) cy_chan_send(c, box(i), NULL);
  cy_chan_close(c);
  cy_chan_close(c);
  RAISES(RUNTIME, "send on a closed channel", cy_chan_send(c, box(9), NULL));
  for (i64 i = 0; i < 3; i++) CHECK(unbox(cy_chan_recv(c)) == i); /* what was sent before is delivered */
  CHECK(cy_chan_recv(c) == NULL);
  RAISES(VALUE, "channel capacity must be between 0 and 2147483647", cy_chan_new(-1, NULL));

  c = cy_chan_new(1, NULL); /* closing wakes blocked senders and receivers */
  cy_chan_send(c, box(1), NULL);
  CyTask* t = cy_spawn(t_send_one, chans(NULL, c));
  cys_sleep(0.02);
  cy_chan_close(c);
  RAISES(RUNTIME, "send on a closed channel", cy_task_join(t, NULL));
  c = cy_chan_new(1, NULL);
  t = cy_spawn(t_recv_one, chans(c, NULL));
  cys_sleep(0.02);
  cy_chan_close(c);
  CHECK(cy_task_join(t, NULL) == NULL);

  for (i64 cap = 1; cap <= 1000; cap *= 10) { /* many senders, many receivers */
    c = cy_chan_new(cap, NULL);
    Refs* ts = Refs_new(0); /* any list of references */
    for (int i = 0; i < 6; i++) Refs_push(ts, cy_spawn(t_produce, chans(NULL, c)));
    for (int i = 0; i < 6; i++) Refs_push(ts, cy_spawn(t_sum, chans(c, NULL)));
    for (int i = 0; i < 6; i++) cy_task_join((CyTask*)ts->data[i], NULL);
    cy_chan_close(c);
    i64 sum = 0;
    for (int i = 6; i < 12; i++) sum += unbox(cy_task_join((CyTask*)ts->data[i], NULL));
    CHECK(sum == 6 * (i64)20000 * 20001 / 2);
  }

  /* a channel in a message in a channel, dropped unread */
  for (int i = 0; i < 100; i++) {
    CyChan *x = cy_chan_new(4, NULL), *y = cy_chan_new(1, NULL);
    cy_chan_send(y, box(i), NULL);
    cy_chan_send(x, chans(y, y), NULL);
    cy_chan_send(x, chans(y, NULL), NULL);
    CyObj* m = cy_chan_recv(x);
    CHECK(IN(m) == OUT(m) && IN(m) != y && ((CyChan*)IN(m))->impl == y->impl && unbox(cy_chan_recv(IN(m))) == i);
  }
  churn(100);
  cy_gc_collect();
}

/* ---- parallel loops */
typedef struct Sum { f64 part[256]; const f64* data; } Sum;
static void p_sum(void* ctx, i64 lo, i64 hi, i64 chunk) {
  Sum* s = ctx;
  f64 t = 0;
  for (i64 i = lo; i < hi; i++) t += s->data ? s->data[i] : 1.0 / (f64)(i + 1);
  s->part[chunk] = t;
}
static f64 par_sum(i64 n, const f64* data) {
  Sum s = { .data = data };
  cy_parallel_for(n, p_sum, &s);
  f64 t = 0;
  for (i64 c = 0; c < cy_par_chunks(n); c++) t += s.part[c];
  return t;
}
typedef struct Marks { i64 n; u8* hit; i64 bad; } Marks;
static void p_mark(void* ctx, i64 lo, i64 hi, i64 chunk) { Marks* m = ctx; for (i64 i = lo; i < hi; i++) m->hit[i]++; }
static void p_fail(void* ctx, i64 lo, i64 hi, i64 chunk) {
  const i64* mask = ctx;
  churn(3);
  for (i64 i = lo; i < hi; i++) if (mask[i]) { MyError* e = cy_alloc(sizeof(MyError), T_MYERROR); e->message = num(i); e->code = i; cy_throw((CyExc*)e, &loc_a); }
}
typedef struct Shared { ListI* out; CyListStr* names; CyS text; DictSI* dict; CyChan* chan; i64 wrong; } Shared;
static void p_objects(void* ctx, i64 lo, i64 hi, i64 chunk) { /* reads the caller's objects, makes its own, collects */
  Shared* s = ctx;
  i64 wrong = 0;
  for (i64 i = lo; i < hi; i++) {
    CyS mine = cy_str_concat(s->text, num(i)); /* all threads append to the same string */
    wrong += !cy_str_endswith(mine, num(i)) || LEN(mine) != LEN(s->text) + LEN(num(i));
    wrong += !cy_str_eq(s->names->data[i % CY_LEN(s->names)], num(i % CY_LEN(s->names)));
    i64* v = DictSI_find(s->dict, s->names->data[i % CY_LEN(s->names)]);
    wrong += !v || *v != i % CY_LEN(s->names);
    DictSI* d = DictSI_new(0);
    for (i64 k = 0; k < 20; k++) DictSI_set(d, cy_str_concat(s->names->data[k], mine), k);
    wrong += DictSI_get(d, cy_str_concat(s->names->data[7], mine), NULL) != 7;
    s->out->data[i] = i * 3;
  }
  if (chunk % 5 == 0) cy_gc_collect();
  __atomic_add_fetch(&s->wrong, wrong, __ATOMIC_RELAXED);
}
static void p_send(void* ctx, i64 lo, i64 hi, i64 chunk) { /* the caller's objects leave from every thread */
  Shared* s = ctx;
  for (i64 i = lo; i < hi; i++) cy_chan_send(s->chan, i % 2 ? &s->names->h : &s->out->h, NULL);
}
static void p_nested(void* ctx, i64 lo, i64 hi, i64 chunk) {
  for (i64 i = lo; i < hi; i++) ((f64*)ctx)[i] = par_sum(1000 + i, NULL);
}
static void p_task(void* ctx, i64 lo, i64 hi, i64 chunk) {
  for (i64 i = lo; i < hi; i++) ((i64*)ctx)[i] = unbox(cy_task_join(cy_spawn(t_double, box(i)), NULL));
}
static CyObj* t_loops(CyObj* a) { bool ok = true; for (int i = 0; i < 200; i++) ok &= par_sum(1000, NULL) == ((Triple*)a)->a; return box(ok); }

static void test_parallel(void) {
  static u8 hit[100000];
  for (i64 n = 0; n < 100000; n = n * 3 + 1) {
    memset(hit, 0, sizeof hit);
    cy_parallel_for(n, p_mark, &(Marks){ n, hit, 0 });
    bool ok = true;
    for (i64 i = 0; i < (i64)sizeof hit; i++) ok &= hit[i] == (i < n);
    CHECK(ok);
  }
  cy_parallel_for(-5, p_mark, NULL);
  CHECK(cy_par_chunks(0) == 0 && cy_par_chunks(-1) == 0 && cy_par_chunks(1) == 1 && cy_par_chunks(INT64_MAX) == cy_par_chunks(1 << 20));
  f64 first = par_sum(1000000, NULL);
  bool ok = true;
  for (int i = 0; i < 100; i++) ok &= par_sum(1000000, NULL) == first; /* bit for bit */
  CHECK(ok);

  i64* mask = calloc(5000, 8); /* the lowest failing index wins, whoever runs it */
  srand(1);
  for (int r = 0; r < 500; r++) {
    memset(mask, 0, 5000 * 8);
    volatile i64 low = 5000;
    for (int k = 0; k <= r % 6; k++) { i64 i = rand() % 5000; mask[i] = 1; }
    for (i64 i = 4999; i >= 0; i--) if (mask[i]) low = i;
    CyHandler h;
    if (CY_TRY(h)) { cy_parallel_for(5000, p_fail, mask); CY_POP(h); ok = false; }
    else ok &= h.exc->h.tid == T_MYERROR && ((MyError*)h.exc)->code == low && cy_str_eq(h.exc->message, num(low)) && h.exc->loc == &loc_a;
  }
  CHECK(ok);
  free(mask);

  Shared s = { ListI_filled(0, 3000, NULL), CyListStr_new(0), cy_str_repeat(S("xyz"), 300, NULL), DictSI_new(0), NULL, 0 };
  for (int i = 0; i < 500; i++) { CyListStr_push(s.names, num(i)); DictSI_set(s.dict, num(i), i); }
  for (int r = 0; r < 20; r++) {
    s.text = cy_str_concat(s.text, S("+")); /* the string that was appended last, which can grow in place */
    cy_parallel_for(3000, p_objects, &s);
  }
  CHECK(s.wrong == 0 && s.out->data[2999] == 8997);
  cy_gc_collect();
  CHECK(cy_str_eq(s.names->data[499], num(499)) && DictSI_get(s.dict, num(499), NULL) == 499);

  s.chan = cy_chan_new(100, NULL);
  cy_parallel_for(100, p_send, &s);
  for (int i = 0; i < 100; i++) {
    CyListStr* l = (CyListStr*)cy_chan_recv(s.chan);
    ok &= l->h.tid == CY_T_LIST_STR ? CY_LEN(l) == 500 && cy_str_eq(l->data[499], num(499)) : CY_LEN(l) == 3000 && ((ListI*)l)->data[2999] == 8997;
  }
  CHECK(ok);

  f64 inner[300];
  cy_parallel_for(300, p_nested, inner);
  for (int i = 0; i < 300; i++) ok &= inner[i] == par_sum(1000 + i, NULL);
  CHECK(ok);
  i64 twice[200];
  cy_parallel_for(200, p_task, twice);
  for (int i = 0; i < 200; i++) ok &= twice[i] == 2 * i;
  CHECK(ok);
  Triple* want = cy_alloc(sizeof(Triple), T_TRIPLE); /* several threads want the pool */
  want->a = par_sum(1000, NULL);
  Refs* ts = Refs_new(0);
  for (int i = 0; i < 8; i++) Refs_push(ts, cy_spawn(t_loops, &want->h));
  for (int i = 0; i < 8; i++) CHECK(unbox(cy_task_join((CyTask*)ts->data[i], NULL)) == 1);
}

/* ---- nasty cases */
static __attribute__((noinline)) void wipe(void) { /* stale references in the stack */
  volatile char pad[8192];
  for (size_t i = 0; i < sizeof pad; i++) pad[i] = 0;
}
static __attribute__((noinline)) CyTask* finished(CyTaskFn fn, CyObj* args) {
  CyTask* t = cy_spawn(fn, args);
  while (!cy_task_done(t)) cys_sleep(1e-4);
  return t;
}
static __attribute__((noinline)) void* join_error(CyTaskFn fn, CyObj* args) { /* the exception */
  CyHandler h;
  if (!CY_TRY(h)) return h.exc;
  cy_task_join(finished(fn, args), NULL);
  CY_POP(h);
  return NULL;
}
static __attribute__((noinline)) void* loop_error(CyParFn fn, void* ctx) {
  CyHandler h;
  if (!CY_TRY(h)) return h.exc;
  cy_parallel_for(1000, fn, ctx);
  CY_POP(h);
  return NULL;
}
static CyObj* t_big_error(CyObj* a) {
  MyError* e = cy_alloc(sizeof(MyError), T_MYERROR);
  CyListStr* l = CyListStr_new(0);
  for (int i = 0; i < 50; i++) CyListStr_push(l, num(i));
  e->message = num(1); e->extra = l;
  cy_throw((CyExc*)e, &loc_a);
}
static CyObj* t_caught(CyObj* a) { /* a MemoryError as a value; its text is not an ordinary object */
  CyHandler h;
  if (CY_TRY(h)) { cy_alloc((size_t)1 << 50, CY_T_BYTES); CY_POP(h); return NULL; }
  return boxp(h.exc);
}
static CyObj* t_same(CyObj* a) { return a; }
static void p_raise(void* ctx, i64 lo, i64 hi, i64 chunk) { /* the first chunks give the other threads time to fail */
  if (chunk < 30) { cys_sleep(2e-4); return; }
  churn(20);
  cy_throw(ctx, NULL);
}
static void test_nasty(void) {
  static const char oom[] = "out of memory (allocating 1125899906842624 bytes)";
  for (int r = 0; r < 10; r++) { /* the Task object is garbage while its exception or its result is copied */
    MyError* x = join_error(t_big_error, NULL);
    CHECK(x && eq(x->message, "item 1") && eq(((CyListStr*)x->extra)->data[49], "item 49"));
    ListI* l = (ListI*)cy_task_join(finished(t_build, box(300)), NULL);
    CHECK(CY_LEN(l) == 300 && l->data[299] == 299);
    wipe();
  }

  MyError* e = cy_alloc(sizeof(MyError), T_MYERROR); /* workers raise an exception that belongs to the caller */
  CyS msg = num(5);
  e->message = msg; e->code = 77; e->loc = &loc_a;
  bool ok = true;
  for (int r = 0; r < 20; r++) {
    MyError* x = loop_error(p_raise, e);
    ok &= x && eq(x->message, "item 5") && x->code == 77 && same_words(e->message, msg);
  }
  CHECK(ok);

  CyExc* m = UNBOXP(CyExc, cy_task_join(cy_spawn(t_caught, NULL), NULL));
  CHECK(m->h.tid == E(MEMORY) && eq(m->message, oom));
  CyObj* mine = t_caught(NULL);
  CyChan* c = cy_chan_new(2, NULL);
  cy_chan_send(c, mine, NULL);
  cy_chan_send(c, boxs(UNBOXP(CyExc, mine)->message), NULL);
  m = UNBOXP(CyExc, cy_chan_recv(c));
  CHECK(m->h.tid == E(MEMORY) && eq(m->message, oom) && eq(UNBOXS(cy_chan_recv(c)), oom));

  /* identity hashes travel along, in every kind of message */
  CyObj *objs[] = { box(1), cy_alloc(sizeof(Triple), T_TRIPLE), &node(NULL, NULL, CY_S_NONE, 1)->h };
  for (int i = 0; i < 3; i++) {
    u64 id = cy_hash_id(objs[i]);
    cy_chan_send(c, objs[i], NULL);
    CHECK(cy_hash_id(cy_chan_recv(c)) == id && cy_hash_id(cy_task_join(cy_spawn(t_same, objs[i]), NULL)) == id);
  }
  for (int n = 0; n < 70; n++) { /* strings on both sides of the limit for travelling without a parcel */
    CyS s = cy_str_repeat(S("\xD8\xB9"), n, NULL);
    cy_chan_send(c, boxs(s), NULL);
    ok &= cy_str_eq(UNBOXS(cy_chan_recv(c)), s);
  }
  CHECK(ok);

  /* chains of channels and of tasks, each inside a message or the result of the next one, end without deep recursion */
#ifndef CY_GC_STRESS
  enum { DEEP = 100000 };
#else
  enum { DEEP = 1000 };
#endif
  for (int i = 0; i < DEEP; i++) {
    CyChan* d = cy_chan_new(1, NULL);
    cy_chan_send(d, chans(c, NULL), NULL);
    c = d;
    if (i % 1000 == 0) { wipe(); cy_gc_collect(); } /* only the messages keep the older ones */
  }
  CyTask* t = cy_spawn(t_none, NULL);
  for (int i = 0; i < 1000; i++) t = finished(t_same, boxp(t));
  t = NULL; c = NULL;
  wipe();
  churn(1000);
  cy_gc_collect();
}

#ifdef MAIN_HEAP /* gc.c has small heaps too */
static CyObj* t_recv_all(CyObj* a) { /* counts the messages that do not fit into the heap of this thread */
  volatile i64 failed = 0;
  for (;;) {
    CyHandler h;
    if (CY_TRY(h)) { CyObj* m = cy_chan_recv(IN(a)); CY_POP(h); if (!m) return box(failed); }
    else failed += h.exc->h.tid == E(MEMORY);
  }
}
typedef struct Reads { CyFile* f; i64 failed; } Reads;
static void p_read(void* ctx, i64 lo, i64 hi, i64 chunk) {
  Reads* r = ctx;
  CyHandler h;
  for (volatile i64 i = lo; i < hi; i++) {
    if (CY_TRY(h)) { cy_file_read_bytes(r->f, i % 2 ? 10 : -1, NULL); CY_POP(h); }
    else __atomic_add_fetch(&r->failed, h.exc->h.tid == E(MEMORY), __ATOMIC_RELAXED);
  }
}
static void test_out_of_memory(void) {
  ListI* l = ListI_filled(1, 10 << 20, NULL);
  CyChan* c = cy_chan_new(1, NULL);
  CyTask* t = cy_spawn(t_recv_all, chans(c, NULL));
  for (int i = 0; i < 40; i++) cy_chan_send(c, &l->h, NULL); /* 3 GB if the parcels were lost */
  cy_chan_close(c);
  CHECK(unbox(cy_task_join(t, NULL)) == 40);
  CyExc* e = join_error(t_none, &l->h);
  CHECK(e && e->h.tid == E(MEMORY));

  CyS p = S("test_thread.tmp"), mb = cy_str_repeat(S("x"), 1 << 20, NULL);
  CyFile* f = cy_open(p, S("w"), 0, NULL);
  for (int i = 0; i < 300; i++) cy_file_write(f, mb, NULL);
  cy_file_close(f);
  Reads r = { cy_open(p, S("rb"), 0, NULL), 0 }; /* a failed read leaves the file usable for all threads */
  cy_parallel_for(200, p_read, &r);
  CHECK(r.failed == 100);
  cy_file_close(r.f);
  cys_remove(p);
}
#endif

/* ---- os.c used by several threads */
static CyListStr* command(const char* mode) {
  CyListStr* l = CyListStr_new(3);
  CyListStr_push(l, S(cy_argv[0])); CyListStr_push(l, S("child")); CyListStr_push(l, S(mode));
  return l;
}
static CyS pattern(i64 i) { return cy_str_repeat(cy_chr('a' + i % 26, NULL), 20 + i % 60, NULL); }
static void p_print(void* ctx, i64 lo, i64 hi, i64 chunk) {
  for (i64 i = lo; i < hi; i++) {
    CyS line = cy_str_concat(pattern(i), S("\n"));
    if (ctx) cy_file_write(ctx, line, NULL); else cy_out(DATA(line), LEN(line));
  }
}
static bool lines_whole(CyS text, i64 want) { /* every line is one letter, repeated */
  i64 n = 0, start = 0;
  for (i64 i = 0; i < LEN(text); i++) {
    if (DATA(text)[i] == '\n') { i64 len = i - start; if (len < 20 || len > 79) return false; start = i + 1; n++; }
    else if (DATA(text)[i] != DATA(text)[start]) return false;
  }
  return n == want && start == LEN(text);
}
static CyObj* t_accept(CyObj* a) { return box(cys_tcp_accept(unbox(a))); }
static CyObj* t_recv(CyObj* a) { return box(CY_LEN(cys_tcp_recv(unbox(a), 100))); }
static CyObj* t_flood(CyObj* a) { CyListU8* b = cy_str_encode(cy_str_repeat(S("x"), 1000000, NULL)); for (int i = 0; i < 50; i++) cys_tcp_send(unbox(a), b); return NULL; }
static CyObj* t_serve(CyObj* a) { /* echoes until the peer closes */
  i64 s = unbox(a), total = 0;
  for (CyListU8* b; CY_LEN(b = cys_tcp_recv(s, 4096)); total += CY_LEN(b)) cys_tcp_send(s, b);
  cys_tcp_close(s);
  return box(total);
}
static CyObj* t_client(CyObj* a) {
  i64 c = cys_tcp_connect(S("127.0.0.1"), unbox(a), 20), ok = 1;
  for (i64 i = 1; i <= 200; i++) {
    CyListU8* b = cy_str_encode(cy_str_repeat(S("x"), i * 7, NULL));
    cys_tcp_send(c, b);
    for (i64 left = i * 7; left > 0;) { i64 n = CY_LEN(cys_tcp_recv(c, left)); ok &= n > 0; left -= n ? n : left; }
  }
  cys_tcp_close(c);
  return box(ok);
}
static CyObj* t_read_output(CyObj* a) { /* until the result is released by another thread */
  volatile i64 n = 0;
  CyHandler h;
  if (CY_TRY(h)) for (;; n++) if (LEN(cys_run_out(unbox(a))) != 200000) return box(-1);
  return box(eq(h.exc->message, "invalid process handle") ? n : -1);
}
static CyObj* t_child(CyObj* a) {
  CyS in = cy_str_repeat(S("0123456789"), 20000, NULL);
  bool ok = true;
  for (int i = 0; i < 5; i++) {
    i64 h = cys_run(command("copy"), in);
    ok &= cys_run_code(h) == 0 && cy_str_eq(cys_run_out(h), in);
    cys_run_free(h);
  }
  return box(ok);
}
static CyObj* t_exit(CyObj* a) { CyExit* e = cy_alloc(sizeof(CyExit), E(EXIT)); e->code = unbox(a); cy_throw(&e->base, NULL); }
static int run_child(const char* mode) {
  if (!strcmp(mode, "print")) cy_parallel_for(20000, p_print, NULL);
  if (!strcmp(mode, "copy")) { CyS s = cy_input(CY_S_NONE, NULL); cy_out(DATA(s), LEN(s)); }
  if (!strcmp(mode, "unjoined")) { /* one failed task per way of losing it, and one that was joined */
    CyHandler h;
    CyTask* t = cy_spawn(t_raise, NULL);
    if (CY_TRY(h)) cy_task_join(t, NULL);
    CyTask* volatile kept = cy_spawn(t_raise, box(1));
    while (!cy_task_done(kept)) cys_sleep(0.001);
  }
  if (!strcmp(mode, "task exit")) cy_task_join(cy_spawn(t_exit, box(5)), NULL);
  if (!strcmp(mode, "exit")) { cy_spawn(t_wait, box(60000)); cys_sleep(0.01); return 4; } /* does not wait for tasks */
  return 0;
}
static void test_os_threads(void) {
  i64 h = cys_run(command("print"), CY_S_NONE);
  CHECK(lines_whole(cys_run_out(h), 20000)); /* one cy_out call is atomic */
  cys_run_free(h);
  CyS path = S("test_thread.tmp");
  CyFile* f = cy_open(path, S("w"), 0, NULL);
  cy_parallel_for(20000, p_print, f);
  cy_file_close(f);
  f = cy_open(path, S("r"), 0, NULL);
  CHECK(lines_whole(cy_file_read(f, -1, NULL), 20000));
  cy_file_close(f);
  cys_remove(path);
  h = cys_run(command("unjoined"), CY_S_NONE);
  CHECK(eq(cys_run_err(h), "Exception in a task that was never joined: MyError: item 1\n"));
  cys_run_free(h);
  h = cys_run(command("task exit"), CY_S_NONE);
  CHECK(cys_run_code(h) == 5 && !LEN(cys_run_err(h)));
  cys_run_free(h);
  f64 t = now();
  h = cys_run(command("exit"), CY_S_NONE);
  CHECK(cys_run_code(h) == 4 && now() - t < 20);
  cys_run_free(h);

  i64 l = cys_tcp_listen(S("127.0.0.1"), 0, 50), port = cys_tcp_port(l);
  CyTask* a = cy_spawn(t_accept, box(l)); /* closing a socket ends the calls that wait on it */
  cys_sleep(0.05);
  cys_tcp_close(l);
  RAISES(OS, "the socket is closed", cy_task_join(a, NULL));
  l = cys_tcp_listen(S("127.0.0.1"), 0, 50);
  port = cys_tcp_port(l);
  i64 c = cys_tcp_connect(S("127.0.0.1"), port, 0), s = cys_tcp_accept(l);
  a = cy_spawn(t_recv, box(s));
  cys_sleep(0.05);
  cys_tcp_close(s);
  { CyHandler e; if (CY_TRY(e)) { CHECK(unbox(cy_task_join(a, NULL)) == 0); CY_POP(e); } else CHECK(eq(e.exc->message, "the socket is closed")); }
  s = cys_tcp_connect(S("127.0.0.1"), port, 0);
  a = cy_spawn(t_flood, box(s)); /* nobody reads */
  cys_sleep(0.2);
  CHECK(!cy_task_done(a));
  cys_tcp_close(s);
  RAISES(OS, "the socket is closed", cy_task_join(a, NULL));
  cys_tcp_close(cys_tcp_accept(l));
  cys_tcp_close(c);
  Refs *clients = Refs_new(0), *servers = Refs_new(0);
  for (int i = 0; i < 16; i++) Refs_push(clients, cy_spawn(t_client, box(port)));
  for (int i = 0; i < 16; i++) Refs_push(servers, cy_spawn(t_serve, box(cys_tcp_accept(l))));
  for (int i = 0; i < 16; i++) {
    CHECK(unbox(cy_task_join((CyTask*)clients->data[i], NULL)) == 1);
    CHECK(unbox(cy_task_join((CyTask*)servers->data[i], NULL)) == 7 * 200 * 201 / 2);
  }
  cys_tcp_close(l);
  for (int r = 0; r < 5; r++) {
    h = cys_run(command("copy"), cy_str_repeat(S("0123456789"), 20000, NULL));
    CyTask *x = cy_spawn(t_read_output, box(h)), *y = cy_spawn(t_read_output, box(h));
    cys_sleep(0.005);
    cys_run_free(h);
    CHECK(unbox(cy_task_join(x, NULL)) >= 0 && unbox(cy_task_join(y, NULL)) >= 0);
  }
  Refs_clear(clients); /* no child inherits the pipes of another one */
  for (int i = 0; i < 8; i++) Refs_push(clients, cy_spawn(t_child, NULL));
  for (int i = 0; i < 8; i++) CHECK(unbox(cy_task_join((CyTask*)clients->data[i], NULL)) == 1);
}

/* ---- stress */
static void stress(void) {
  i64 sum = 0;
  for (int i = 0; i < 3000; i++) sum += unbox(cy_task_join(cy_spawn(t_double, box(i)), NULL));
  CHECK(sum == 3000 * 2999);
  Refs* ts = Refs_new(0);
  sum = 0;
  for (int i = 0; i < 1000; i++) Refs_push(ts, cy_spawn(t_double, box(i)));
  for (int i = 0; i < 1000; i++) sum += unbox(cy_task_join((CyTask*)ts->data[i], NULL));
  CHECK(sum == 1000 * 999);
  Refs_clear(ts); /* all alive at the same time */
  for (int i = 0; i < 500; i++) Refs_push(ts, cy_spawn(t_wait, box(100)));
  for (int i = 0; i < 500; i++) cy_task_join((CyTask*)ts->data[i], NULL);
  for (int i = 0; i < 2000; i++) cy_spawn(t_none, NULL); /* never joined */
  CyChan *a = cy_chan_new(1, NULL), *b = cy_chan_new(1, NULL);
  CyTask* t = cy_spawn(t_echo, chans(a, b));
  bool ok = true;
  for (i64 i = 0; i < 50000; i++) { cy_chan_send(a, box(i), NULL); ok &= unbox(cy_chan_recv(b)) == i; }
  cy_chan_close(a);
  cy_task_join(t, NULL);
  f64 want = par_sum(100, NULL);
  for (int i = 0; i < 100000; i++) ok &= par_sum(100, NULL) == want;
  for (int i = 0; i < 300; i++) { ok &= par_sum(100, NULL) == want; cys_sleep(i % 4 * 1e-4); } /* workers falling asleep */
  CHECK(ok);
}

/* ---- measurements */
static void p_work(void* ctx, i64 lo, i64 hi, i64 chunk) {
  f64 t = 0;
  for (i64 i = lo; i < hi; i++) { f64 x = (f64)i; for (int k = 0; k < 100; k++) x = x * 0.999 + 1.5; t += x; }
  ((f64*)ctx)[chunk] = t;
}
static void p_nothing(void* ctx, i64 lo, i64 hi, i64 chunk) { }
static int by_value(const void* a, const void* b) { f64 x = *(const f64*)a, y = *(const f64*)b; return (x > y) - (x < y); }
static f64 median(f64* v, int n) { qsort(v, (size_t)n, sizeof *v, by_value); return v[n / 2]; }

static void measure(void) {
  enum { N = 2000 };
  static f64 v[N];
  static f64 part[256];
  cy_task_join(cy_spawn(t_double, box(1)), NULL);
  for (int i = 0; i < N; i++) { f64 t = now(); cy_task_join(cy_spawn(t_double, box(1)), NULL); v[i] = now() - t; }
  f64 warm = median(v, N);
  Refs* ts = Refs_new(0);
  cys_sleep(2.5); /* until the idle threads have gone */
  f64 t = now();
  for (int i = 0; i < 200; i++) Refs_push(ts, cy_spawn(t_wait, box(300)));
  f64 cold = (now() - t) / 200;
  for (int i = 0; i < 200; i++) cy_task_join((CyTask*)ts->data[i], NULL);
  fprintf(stderr, "spawn+join: median %.1f us; spawn with a new thread: %.1f us\n", warm * 1e6, cold * 1e6);

  CyChan *a = cy_chan_new(1, NULL), *b = cy_chan_new(1, NULL);
  CyTask* e = cy_spawn(t_echo, chans(a, b));
  t = now();
  for (i64 i = 0; i < 100000; i++) { cy_chan_send(a, box(i), NULL); cy_chan_recv(b); }
  f64 pong = (now() - t) / 100000;
  cy_chan_close(a);
  cy_task_join(e, NULL);
  a = cy_chan_new(1024, NULL);
  e = cy_spawn(t_sum, chans(a, NULL));
  t = now();
  for (i64 i = 0; i < 2000000; i++) cy_chan_send(a, box(i), NULL);
  cy_chan_close(a);
  cy_task_join(e, NULL);
  fprintf(stderr, "channel: round trip %.2f us, stream of ints %.0f ns/message\n", pong * 1e6, (now() - t) * 1e9 / 2000000);

  par_sum(1000, NULL);
  for (int i = 0; i < N; i++) { t = now(); cy_parallel_for(256, p_nothing, NULL); v[i] = now() - t; }
  f64 hot = median(v, N);
  for (int i = 0; i < 200; i++) { cys_sleep(0.002); t = now(); cy_parallel_for(256, p_nothing, NULL); v[i] = now() - t; }
  fprintf(stderr, "empty parallel_for: back to back %.2f us, after a pause %.2f us (medians)\n", hot * 1e6, median(v, 200) * 1e6);

  for (i64 n = 2000; n <= 20000000; n *= 100) {
    f64 best1 = 1e9, best2 = 1e9;
    for (int r = 0; r < (n > 1000000 ? 2 : 50); r++) {
      t = now();
      for (i64 c = 0; c < 256; c++) p_work(part, n * c / 256, n * (c + 1) / 256, c);
      f64 d = now() - t;
      if (d < best1) best1 = d;
      t = now();
      cy_parallel_for(n, p_work, part);
      d = now() - t;
      if (d < best2) best2 = d;
    }
    fprintf(stderr, "loop of %.3g ms: %.1f times faster on %d threads\n", best1 * 1e3, best1 / best2, (int)cy_cpu_count());
  }

  Node* chain = NULL;
  for (int i = 0; i < 1000000; i++) chain = node(chain, NULL, num(i), i);
  t = now();
  CyParcel* p = cy_pack(&chain->h);
  f64 pack = now() - t;
  t = now();
  chain = (Node*)cy_unpack(p);
  f64 unpack = now() - t;
  ListI* l = ListI_filled(3, 32 << 20, NULL);
  t = now();
  l = trip(l);
  fprintf(stderr, "parcels: pack %.0f ns/object, unpack %.0f ns/object, 256 MB list there and back %.2f GB/s\n",
          pack * 1e9 / 2e6, unpack * 1e9 / 2e6, 0.268 / (now() - t));
  CHECK(l->data[5] == 3 && chain->value == 999999);
}
void cy_user_main(void) {
  if (cy_argc > 2 && !strcmp(cy_argv[1], "child")) cy_exit(run_child(cy_argv[2]));
  int rounds = cy_argc > 2 && !strcmp(cy_argv[1], "stress") ? atoi(cy_argv[2]) : 1;
  bool quick = cy_argc > 1;
  test_nasty();
#ifdef MAIN_HEAP
  test_out_of_memory();
#endif
#ifdef CY_GC_STRESS
  fprintf(stderr, "test_thread: %d checks, %d failed\n", checks, failures);
  cy_exit(failures != 0);
#endif
  test_parcels();
  test_tasks();
  test_channels();
  test_parallel();
  test_os_threads();
  f64 t = now();
  for (int i = 0; i < rounds; i++) stress();
  fprintf(stderr, "stress: %.2f s per round\n", (now() - t) / rounds);
  if (!quick) measure();
  fprintf(stderr, "test_thread: %d checks, %d failed\n", checks, failures);
  cy_exit(failures != 0);
}
