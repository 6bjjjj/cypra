/* Cypra runtime interface. Included by every generated program and by the runtime sources.
   Inline fast paths live here; slow paths live in gc.c, str.c, os.c, thread.c. */
#ifndef CYPRA_H
#define CYPRA_H
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef int8_t i8;   typedef int16_t i16;  typedef int32_t i32;  typedef int64_t i64;
typedef uint8_t u8;  typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef float f32;   typedef double f64;

#define CY_LIKELY(x) __builtin_expect(!!(x), 1)
#define CY_UNLIKELY(x) __builtin_expect(!!(x), 0)
#define CY_COLD __attribute__((cold, noinline))
#define CY_NORET __attribute__((noreturn))
#define CY_INLINE static inline __attribute__((always_inline, unused))
#define CY_UNUSED __attribute__((unused))
/* A variable of a header: one for the whole program, also when its C code is divided into several files (`static` would give each file its own,
   and the compiler then has to keep everything that uses the header in one file). It starts with zeros; its name must be unique. */
#define CY_ONE __attribute__((common))

/* ------------------------------------------------------------------ processors */

/* The level of the processor, 1 to 4, see cpu.h. It does not change while the program runs. */
extern int cy_cpu;
/* Instructions that belong to no level: a set of these bits. The functions of bits.h that need them, and cgen/wide.rs, ask it. */
extern int cy_special;
enum { CY_HAS_SHA = 1, CY_HAS_CLMUL = 2 };
const char* cy_cpu_describe(void); /* one line with its name and level */
#define CY_CPU_DESCRIBE 1 /* std/gpu.h asks whether there is such a function */
/* Sixteen bytes in one register, for the struct Block of std/bits.cyp. In lists and objects such values lie at multiples of 8. */
typedef u64 CyV16 __attribute__((vector_size(16), aligned(8)));
/* A function for processors of level 3. It may take static functions without this mark into itself, and compiles them for that level then. */
#ifndef CY_TRY_512
#define CY_V3 __attribute__((target("avx2,bmi,bmi2,lzcnt,popcnt,f16c")))
#else /* for measurements of what level 4 would bring, with a C compiler that is called with -DCY_TRY_512 */
#define CY_V3 __attribute__((target("avx512f,avx512bw,avx512cd,avx512dq,avx512vl,avx2,bmi,bmi2,lzcnt,popcnt,f16c")))
#endif
/* Behind CY_V3, for functions without loops over elements: they gain from the instructions, but not from longer vectors. gcc would copy an object
   with one write of 32 bytes and one of 24, and the next read of 16 that touches both has to wait until they are in the cache. */
#if defined(__GNUC__) && !defined(__clang__)
#define CY_16 __attribute__((target("prefer-vector-width=128")))
#else
#define CY_16
#endif
/* Nobody may conclude from the inside of this function what it reads or leaves alone. */
#if defined(__GNUC__) && !defined(__clang__)
#define CY_NOIPA __attribute__((noipa))
#else
#define CY_NOIPA __attribute__((noinline, optnone))
#endif
/* The same for level 4: only for lanes, see cgen/masks.rs */
#define CY_V4 __attribute__((target("avx512f,avx512bw,avx512cd,avx512dq,avx512vl,avx2,bmi,bmi2,lzcnt,popcnt,f16c")))
/* A function in a C header that gains from newer processors: loops over many elements that the C compiler can turn into vectors.

     CY_LEVELS(void, brighten, (u8* d, i64 n, u8 by), (d, n, by)) { for (i64 i = 0; i < n; i++) d[i] = d[i] > 255 - by ? 255 : d[i] + by; }

   defines `static void brighten(u8* d, i64 n, u8 by)`, compiled twice; a call takes the version for the processor that the program runs on.
   Inside, `cy_level` is a constant, 3 or 1, for loops that need another form without AVX2 (which has the first multiplication of 32 bits).
   What the function calls must be `static inline` or a macro to be compiled for that processor as well. Both versions must give the same results;
   vectors of a fixed size (vector_size(16)) stay as they are. One call costs about a nanosecond: mark the function that has the loop, not one
   that is called for every element. */
#define CY_OPEN_(...) __VA_ARGS__
#if defined(__x86_64__) && !defined(__AVX2__) && !defined(CY_NO_WIDE)
#define CY_LEVELS(R, f, params, args) \
  static inline __attribute__((always_inline, unused)) R f##_any(const int cy_level, CY_OPEN_ params); \
  static __attribute__((noinline, unused)) CY_V3 R f##_v3 params { return f##_any(3, CY_OPEN_ args); } \
  static __attribute__((noinline, unused)) R f##_v1 params { return f##_any(1, CY_OPEN_ args); } \
  static inline __attribute__((unused)) R f params { return cy_cpu >= 3 ? f##_v3 args : f##_v1 args; } \
  static inline __attribute__((always_inline, unused)) R f##_any(const int cy_level, CY_OPEN_ params)
#else
#ifdef __AVX2__
#define CY_LEVEL_HERE 3
#else
#define CY_LEVEL_HERE 1
#endif
#define CY_LEVELS(R, f, params, args) \
  static inline __attribute__((always_inline, unused)) R f##_any(const int cy_level, CY_OPEN_ params); \
  static __attribute__((unused)) R f params { return f##_any(CY_LEVEL_HERE, CY_OPEN_ args); } \
  static inline __attribute__((always_inline, unused)) R f##_any(const int cy_level, CY_OPEN_ params)
#endif

/* ------------------------------------------------------------------ objects and types */

/* Every GC object starts with this header. tid 0 means "free slot". */
typedef struct CyObj { u32 tid; u32 flags; } CyObj;

enum { CY_LEAF = 0,   /* no pointers inside */
       CY_RECORD = 1, /* fixed size; ptrs = byte offsets from the object start */
       CY_ARRAY = 2   /* header (8 bytes) then elements of `size` bytes; ptrs = offsets inside one element.
                         The whole slot is scanned; unused elements are zero. */ };

typedef struct CyType {
  const char* name;
  u32 kind;
  u32 size;                                   /* RECORD: object size. ARRAY: element size. */
  u32 nptrs;
  const u32* ptrs;                            /* An odd offset stands for a text in 16 bytes that start one byte before it: an address and a word
                                                 that is 0 or has its top bit set when there is none. The address leads into an object without references. */
  u32 parent;                                 /* parent class tid, 0 if none */
  void (*finalize)(void* obj);                /* called when the object dies (or NULL) */
  void (*clone)(void* copy, const void* src); /* extra work after a byte copy between threads (or NULL) */
} CyType;

/* Fixed type ids. The compiler emits cy_types[] whose first CY_T_USER rows are CY_BUILTIN_TYPES. */
enum { CY_T_FREE = 0, CY_T_PTRS, CY_T_BYTES, CY_T_CLOSURE, CY_T_FILE, CY_T_TASK, CY_T_CHAN,
       CY_T_LIST_STR, CY_T_BUF_STR, CY_T_LIST_U8, CY_T_BUF_U8, CY_T_PY, CY_T_HANDLE, CY_T_OWNER, CY_T_USER = 16 };

extern const CyType cy_types[];
extern const u32 cy_type_count;
/* Addresses of pointer-sized global slots that may refer to GC objects (main thread's roots); that of a text + 1. */
extern void** const cy_globals[];
extern const u32 cy_global_count;

typedef struct CyLoc { const char* file; const char* func; i32 line; i32 col; } CyLoc;
/* Function table for tracebacks; count is 0 when not emitted. Not sorted. */
typedef struct CyFuncInfo { const void* addr; const char* name; const char* file; i32 line; } CyFuncInfo;
extern const CyFuncInfo cy_funcs[];
extern const u32 cy_func_count;

/* ------------------------------------------------------------------ strings */

/* A text is a value of 16 bytes, see text.h: up to 15 bytes of UTF-8 in place, or the address and length of more. { 0, 0 } is no text (None).
   Two numbers and no union with the address in it: gcc keeps only plain structs of numbers in registers when they are copied. */
typedef struct CyS { u64 a, b; } CyS;

/* Lists share one layout. Length and capacity are stored as pointers so that stores to int64 elements cannot alias
   them: this lets the C compiler hoist length loads and drop bounds checks. */
#define CY_LIST_FIELDS(T) CyObj h; T* data; void* lenp; void* capp;
#define CY_LEN(l) ((i64)(intptr_t)(l)->lenp)
#define CY_CAP(l) ((i64)(intptr_t)(l)->capp)
#define CY_SET_LEN(l, n) ((l)->lenp = (void*)(intptr_t)(n))
#define CY_SET_CAP(l, n) ((l)->capp = (void*)(intptr_t)(n))
/* Flag in the object header in front of the elements of a list: they are on the stack, see BG_OWN in gen.h. */
#define CY_FIRST 1u
typedef struct CyListStr { CY_LIST_FIELDS(CyS) } CyListStr;
typedef struct CyListU8 { CY_LIST_FIELDS(u8) } CyListU8;
/* A list may be one object with its elements, see L_(whole_)() in list.h: they lie there, with a header like the one of those on the stack in front of them. */
#define CY_WHOLE_AT (sizeof(CyListU8) + sizeof(CyObj))

/* dict/set layout, instantiated by dict.h and set.h. Entries keep insertion order; hash 0 marks a hole.
   `index` is an open-addressing table (a CY_T_BYTES object's payload) of entry numbers + 1; up to 8 entries have none, but one byte each in `tags`. */
#define CY_DICT_ENTRY(K, V) { u64 hash; K key; V val; }
#define CY_SET_ENTRY(K) { u64 hash; K key; }
#define CY_DICT_FIELDS(E) CyObj h; E* ents; u32* index; i64 count; i64 used; u64 tags; i64 mask; u32 cap; u32 first; /* no live entry before it */

/* Function value: code is called as code(env, args...). */
typedef struct CyClosure { CyObj h; void* code; void* env; } CyClosure;

/* ------------------------------------------------------------------ exceptions */

/* Prefix of every exception class. message is what the program sees (str(e), e.args), the same text as in CPython; detail is what only the report
   of an exception that nobody catches says in addition: "IndexError: list index out of range (index 5, length 3)". */
typedef struct CyExc { CyObj h; CyS message; const CyLoc* loc; CyS detail; } CyExc;

typedef enum { CY_E_EXCEPTION, CY_E_VALUE, CY_E_INDEX, CY_E_KEY, CY_E_TYPE, CY_E_ZERODIV, CY_E_OVERFLOW, CY_E_NONE,
               CY_E_OS, CY_E_FILENOTFOUND, CY_E_RUNTIME, CY_E_ASSERT, CY_E_MEMORY, CY_E_EOF, CY_E_STOPITER,
               CY_E_EXIT, /* SystemExit: exit() unwinds the stack so that finally blocks run */
               CY_E_NAME, CY_E_UNBOUND, CY_E_ATTRIBUTE,
               CY_E_PERMISSION, CY_E_EXISTS, CY_E_ISDIR, CY_E_NOTDIR, CY_E_REFUSED, CY_E_RESET, CY_E_PIPE, CY_E_TIMEOUT, /* OSErrors */ CY_E_UNICODE,
               CY_E_INTERRUPT, /* KeyboardInterrupt */
               CY_E_COUNT } CyExcKind;
extern const u32 cy_exc_tid[CY_E_COUNT]; /* emitted by the compiler */

typedef struct CyJmp { void* r[32]; } CyJmp;
__attribute__((returns_twice)) int cy_setjmp(CyJmp*);
CY_NORET void cy_longjmp(CyJmp*, int);

/* With --debug every function records itself and its current statement, for call stacks with exact lines. */
typedef struct CyFrame { struct CyFrame* prev; const char* name; const CyLoc* at; } CyFrame;

typedef struct CyHandler { struct CyHandler* prev; CyExc* exc; CyFrame* frames; i32 show_depth, gens; CyJmp jb; } CyHandler;
/* if (CY_TRY(h)) { body; CY_POP(h); } else { h.exc is the exception; the handler is already popped } */
#define CY_TRY(H) ((H).prev = cy_th.handlers, (H).frames = cy_th.frames, (H).show_depth = cy_th.show_depth, (H).gens = cy_th.gens, cy_th.handlers = &(H), cy_setjmp(&(H).jb) == 0)
#define CY_POP(H) (cy_th.handlers = (H).prev)

bool cy_on_main(void);      /* is this the thread that runs the modules? */
CY_COLD CY_NORET void cy_throw(CyExc* e, const CyLoc* loc);  /* loc may be NULL: keeps e->loc (re-raise) */
#ifndef _WIN32
const char* cy_getenv(const char* name);
bool cy_setenv(const char* name, const char* value); /* instead of setenv() and unsetenv(), which free what other threads read, see os.c */
#else
#define cy_getenv getenv /* the C library has a table of its own there, which we never change while threads run */
#endif
CY_COLD CY_NORET void cy_raise(CyExcKind kind, const CyLoc* loc, const char* fmt, ...) __attribute__((format(printf, 3, 4)));
CY_COLD CY_NORET void cy_raise_more(CyExcKind kind, const CyLoc* loc, const char* text, const char* fmt, ...); /* fmt: the detail of the report */
CY_COLD CY_NORET void cy_fail_index(i64 index, i64 len, const CyLoc* loc);
CY_COLD CY_NORET void cy_fail_index_of(i64 index, i64 len, const CyLoc* loc, const char* text);
/* A function for every text: a text as one more argument would make the code around a test look larger to the C compiler, which then inlines less. */
#define CY_FAILS(INDEX, ZERO) \
  INDEX(set, "list assignment index out of range") INDEX(pop, "pop index out of range") INDEX(tup, "tuple index out of range") \
  INDEX(u8, "index out of range") INDEX(u8set, "bytearray index out of range") \
  ZERO(div, "integer division or modulo by zero") ZERO(mod, "integer modulo by zero") \
  ZERO(fdiv, "float division by zero") ZERO(ffloor, "float floor division by zero") ZERO(fmod, "float modulo")
#define CY_FAIL_INDEX(N, TEXT) CY_COLD CY_NORET void cy_fail_index_##N(i64 index, i64 len, const CyLoc* loc);
#define CY_FAIL_ZERO(N, TEXT) CY_COLD CY_NORET void cy_fail_zero_##N(const CyLoc* loc);
CY_FAILS(CY_FAIL_INDEX, CY_FAIL_ZERO)
CY_COLD CY_NORET void cy_fail_overflow(const CyLoc* loc);
CY_COLD CY_NORET void cy_fail_none(const CyLoc* loc);
/* An object of class `cls` lacks attribute `name` (Python's AttributeError). */
CY_COLD CY_NORET void cy_fail_attr(const char* cls, const char* name, const CyLoc* loc);
CY_COLD CY_NORET void cy_fail_zerodiv(const CyLoc* loc);
CY_INLINE bool cy_isinstance(const void* obj, u32 tid) {
  u32 t = ((const CyObj*)obj)->tid;
  while (t) { if (t == tid) return true; t = cy_types[t].parent; }
  return false;
}

/* ------------------------------------------------------------------ allocation */

/* Size classes: 16..128 step 8 (classes 0-14), 144..256 step 16 (15-22), then four per doubling up to 8192 (23-42). Objects lie on
   multiples of 8. */
#define CY_SMALL_MAX 8192
#define CY_NCLASSES 43
#define CY_CLASS_BIG_(n, lg) (23 + ((lg) - 8) * 4 + (u32)((((n) - 1) >> ((lg) - 2)) & 3)) /* 256 < n: lg = floor(log2(n - 1)) >= 8 */
#define CY_SIZE_CLASS(n) ((u32)((n) <= 16 ? 0 : (n) <= 128 ? ((n) + 7) / 8 - 2 : (n) <= 256 ? ((n) + 15) / 16 + 6 \
  : CY_CLASS_BIG_((u64)(n), 63 - (u32)__builtin_clzll((u64)(n) - 1)))) /* 1 <= n <= CY_SMALL_MAX */
CY_INLINE u32 cy_size_class(size_t n) { return CY_SIZE_CLASS(n); }
CY_INLINE size_t cy_class_size(u32 c) {
  if (c < 15) return (size_t)(c + 2) * 8;
  if (c < 23) return (size_t)(c - 6) * 16;
  u32 lg = 8 + (c - 23) / 4, q = (c - 23) % 4;
  return ((size_t)1 << lg) + ((size_t)(q + 1) << (lg - 2));
}

/* Bare objects have no header: each type of them has size class CY_NCLASSES + k with blocks of its own, and the block knows the type.
   The low four bits of a reference to one are free for the program (three with cy_alloc_bare8). No other thread ever sees such an object. */
#define CY_NBARE 64

typedef struct CyHeap CyHeap;
#define CY_SHOWN 64
typedef struct CyThread {
  char* cur[CY_NCLASSES + CY_NBARE]; /* [cur, end) is zeroed free memory made of whole slots of that class */
  char* end[CY_NCLASSES + CY_NBARE];
  CyHandler* handlers;
  CyHeap* heap;
  void* stack_base;       /* highest stack address to scan */
  char* stack_end;        /* functions that go as deep as data is nested go down to here, see cy_deep() */
  void* extra;            /* the exception raised last (CyExc*), see cys_raised_type() */
  CyFrame* frames;        /* innermost recorded call (--debug only) */
  const void* showing[CY_SHOWN]; /* objects whose repr is being built, so that cycles end */
  struct CyDeep* deep;    /* the same for levels from CY_SHOWN on, see cy_show_deep() */
  i32 show_depth;
  u32 fiber;              /* number of the fiber that runs; 0 is the thread's own stack */
  u32 owned, own_most;    /* cells of cys_own() that this thread has got since it counted them, and how many open ones it may have before it collects */
  u32 next_id;            /* last identity number given out by cy_hash_id */
  CyHandler* chunk;       /* does this thread work on rounds of a shared loop (cores_rt.h)? Where it goes when they fail */
  bool sharing;           /* has this thread shared a loop out? */
  bool reach_full;        /* cy_reaches() said yes because there were too many objects */
  char* low;              /* how far down the stack of `low_fiber` the last collection looked, or where it was cleared since */
  u32 low_fiber, collections;
  i64 others;             /* how often other code of the program ran in this thread while a function of the library waited: another fiber, or the function of a signal */
  i32 gens;               /* generators at work that StopIteration could leave (cgen/stops.rs): on its way through one it becomes a RuntimeError */
  i64 date_at;            /* the second for which `date` holds the line of a server's answers with its date, `date_n` bytes; 0: none yet. See http_date() in os.c */
  i32 date_n;
  char date[44];
  bool line_ended;        /* had the last line that input() gave this thread an end? */
  u64 serial, odd;        /* number of the last large object of this thread, and what `serial` was when something happened that may keep one (cy_odd) */
  u32 sender_n;           /* so many bytes of `sender` are the address (struct sockaddr_storage) that the last packet of this thread came from, see cys_udp_recv() */
  u64 sender[16];
} CyThread;
#if defined(CY_MT) && defined(_WIN32) && defined(__x86_64__)
/* CY_MT is defined for the runtime and the program when the program uses threads. gcc's __thread is an emulation on
   Windows that costs a 40 ns call; this is the native access sequence (the variable lives in gc.c, section .tls$CY). */
CY_INLINE __attribute__((const)) CyThread* cy_self(void) {
  char* p;
  __asm__("movl _tls_index(%%rip), %k0\n\tmovq %%gs:0x58, %%rax\n\tmovq (%%rax,%0,8), %0\n\tleaq cy_th_tls@SECREL32(%0), %0"
          : "=&r"(p) : : "rax");
  return (CyThread*)(void*)p;
}
#define cy_th (*cy_self())
#elif defined(CY_MT)
extern __thread CyThread cy_th;
#else
extern CyThread cy_th;
#endif

/* For functions of the library that call themselves as often as data is nested, which a visitor of a server may decide. A full stack ends the program (RecursionError), so they
   raise a RuntimeError while a quarter of it is still free. */
CY_COLD CY_NORET void cy_too_deep(void);
bool cy_show_enter(const void* container); /* gc.c: the text of it is being made; false: already, so it holds itself */
#define CY_STACK(base) (cy_th.stack_base = (base), cy_th.stack_end = (char*)cy_th.stack_base - ((cy_th.fiber ? 6 : 48) << 20))
CY_INLINE void cy_deep(void) {
#if defined(__x86_64__) /* __builtin_frame_address() would cost every function that asks a register */
  char* sp;
  __asm__("movq %%rsp, %0" : "=r"(sp));
#elif defined(__aarch64__)
  char* sp;
  __asm__("mov %0, sp" : "=r"(sp));
#else
  char* sp = (char*)__builtin_frame_address(0);
#endif
  if (CY_UNLIKELY(sp < cy_th.stack_end)) cy_too_deep();
}

/* Identity hash of a class instance: a number kept in the header, so that it survives copying to another thread. */
CY_INLINE u64 cy_hash_id(void* obj) {
  CyObj* o = obj;
#ifdef CY_MT
  /* two iterations of a parallel loop may hash the same object for the first time */
  u32 id = __atomic_load_n(&o->flags, __ATOMIC_RELAXED);
  if (CY_UNLIKELY(!id)) {
    u32 mine = ++cy_th.next_id ? cy_th.next_id : 1;
    if (__atomic_compare_exchange_n(&o->flags, &id, mine, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) id = mine;
  }
#else
  if (!o->flags) o->flags = ++cy_th.next_id ? cy_th.next_id : 1;
  u32 id = o->flags;
#endif
  u64 x = id * 0x9E3779B97F4A7C15ull;
  return x ^ (x >> 29);
}

/* Not declared as `malloc`: gcc could then move accesses to an object beyond the end of the region that gives its memory back. */
__attribute__((noinline)) void* cy_alloc_slow(size_t size, u32 tid);
void* cy_alloc_unset(size_t size, u32 tid); /* only for arrays of numbers: a large one is not cleared */
/* With the address sanitizer (tests/tools/sane.py) memory of the collector that no object has is locked: a use of an object after its end, or of
   what lies behind it, is reported at once. gc.c itself is compiled with CY_LOCKS instead, because it may look everywhere. */
#if defined(__SANITIZE_ADDRESS__) || defined(CY_LOCKS)
void __asan_poison_memory_region(const volatile void* p, size_t n);
void __asan_unpoison_memory_region(const volatile void* p, size_t n);
#define CY_LOCK(p, n) __asan_poison_memory_region(p, n)
#define CY_UNLOCK(p, n) __asan_unpoison_memory_region(p, n)
/* an object of fixed size does not use the rest of its slot; lists and texts do */
#define CY_LOCK_REST(p, size, slot, tid) do { if (cy_types[tid].kind == CY_RECORD && (size) < (slot)) CY_LOCK((char*)(p) + (size), (slot) - (size)); } while (0)
#else
#define CY_LOCK(p, n) ((void)0)
#define CY_UNLOCK(p, n) ((void)0)
#define CY_LOCK_REST(p, size, slot, tid) ((void)0)
#endif
/* Something outside of the heap that belongs to an object of the program: a buffer of the graphics card, a font, a window.
     typedef struct { CyHandle h; int number; } Mine;
     static void mine_free(void* cell) { close_it(((Mine*)cell)->number); }
     Mine* m = cy_handle(sizeof(Mine), mine_free);
   When nothing refers to the cell any more, the collector calls mine_free(cell): in the middle of some allocation on the thread that made it, or
   when that thread ends. The function must not allocate, raise or wait. It is called once; cy_handle_drop(cell) does it earlier and may be
   repeated. For Cypra the cell is a `File`; an object with such a field cannot be sent to another thread. */
#define CY_HANDLES 1
typedef struct CyHandle { CyObj h; void (*free)(void* cell); } CyHandle;
void* cy_handle(size_t size, void (*free)(void* cell)); /* zero behind the head */
void cy_handle_drop(void* cell);
/* One of the objects that a socket or a child process belongs to, see cys_own() in os.c. Unlike a CyHandle it may be sent to other threads. */
typedef struct CyOwner { CyObj h; i64 handle; } CyOwner;
void cy_owner_gone(void* cell);
void cy_owner_more(void* cell, const void* from);
void cy_gc_external(size_t bytes); /* memory elsewhere counts when the time of the next collection is chosen */
u64 cy_gc_epoch(void);            /* changes with every collection of this thread: a pointer that nothing else holds is no longer valid then */
bool cy_dec_f64(const char* p, const char* end, f64* out); /* a decimal number without sign and spaces, correctly rounded; false: it is none */
bool cy_dec_scaled(u64 w, i64 q, f64* out);               /* w * 10^q for a w below 10^19; false: the rounding stays open, cy_dec_f64 decides it */
CyObj* cy_clone(const CyObj* o);  /* a new object with the same fields, for copy.copy() */
/* Zeroed object of `size` bytes including the header, with the type id set. */
CY_INLINE void* cy_alloc(size_t size, u32 tid) {
  if (CY_LIKELY(size <= CY_SMALL_MAX)) {
    u32 c = cy_size_class(size);
    char* p = cy_th.cur[c];
    size_t sz = cy_class_size(c);
    if (CY_LIKELY((size_t)(cy_th.end[c] - p) >= sz)) {
      cy_th.cur[c] = p + sz;
      CY_UNLOCK(p, sz);
      ((CyObj*)p)->tid = tid;
      CY_LOCK_REST(p, size, sz, tid);
      return p;
    }
  }
  return cy_alloc_slow(size, tid);
}
/* The same at a multiple of 16, for references whose low four bits have a meaning: other objects lie on multiples of 8 */
CY_INLINE void* cy_alloc16(size_t size, u32 tid) { return cy_alloc((size + 15) & ~(size_t)15, tid); }
__attribute__((noinline)) void* cy_alloc_bare_slow(size_t size, u32 k, u32 tid);
/* Zeroed object without a header, of the k-th type that has none, in a slot of `size` bytes; size <= 256 */
CY_INLINE void* cy_alloc_bare_slot(size_t size, u32 k, u32 tid) {
  char* p = cy_th.cur[CY_NCLASSES + k];
  if (CY_UNLIKELY((size_t)(cy_th.end[CY_NCLASSES + k] - p) < size)) return cy_alloc_bare_slow(size, k, tid);
  cy_th.cur[CY_NCLASSES + k] = p + size;
  CY_UNLOCK(p, size);
  return p;
}
CY_INLINE void* cy_alloc_bare(size_t size, u32 k, u32 tid) { return cy_alloc_bare_slot((size + 15) & ~(size_t)15, k, tid); }
/* The same at a multiple of 8: only the low three bits of a reference are free */
CY_INLINE void* cy_alloc_bare8(size_t size, u32 k, u32 tid) { return cy_alloc_bare_slot(size <= 16 ? 16 : (size + 7) & ~(size_t)7, k, tid); }
/* Usable bytes of the slot that holds obj (>= the requested size), header included. */
size_t cy_usable_size(const void* obj);
/* Grow an ARRAY/LEAF buffer to at least new_size bytes (header included), keeping the first keep_size bytes. In place when possible.
   The tail beyond keep_size is zero. The old buffer stays valid memory (the GC frees it later). */
void* cy_grow(void* old, size_t keep_size, size_t new_size);
void* cy_grow_own(void* old, size_t keep_size, size_t new_size);
void cy_sweep_stack(void); /* clears what functions that have returned left on the stack, see effects/regions.rs, Sweeps */
void cy_give_back(void* old); /* a large object that nobody will look at again */
/* A field or variable whose texts, or lists of numbers, nobody else ever gets hold of (cgen/lone.rs) had `old` until now and has `now` instead, the
   addresses of their bytes. When the one it had is large and was noted as its own, the memory goes back at once; returns whether it did. `now` is noted
   when it was made after `since`, an earlier value of cy_th.serial, while everything else that was made in the meantime cannot be reached any
   more, or with CY_SURE. */
#define CY_SURE (~(u64)0)
#define CY_SHARED (~(u64)0 - 1)
bool cy_replaced(const void* old, const void* now, u64 since);
/* Memory for a moment, with any contents, which the collector does not look into; NULL: there is none. A lot of it comes from the heap and is free
   for lists and texts afterwards, while malloc() would keep it. */
void* cy_scratch(size_t bytes);
void cy_scratch_end(void* p, size_t bytes);
void* cy_grow_text(void* old, size_t keep_size, size_t need, size_t new_size, bool own); /* a CY_T_BYTES object; the tail has any contents */
/* A region: everything that was allocated between the two calls is garbage at the second one and is given back at once. The compiler uses
   it where it has proved that (cgen/regions.rs). `classes` are the size classes that most objects made there have (NULL: the first n).
   Nothing is given back when the collector ran in between, when something with a finalizer was made or when an exception was raised. When an
   exception leaves a region, the second call may be left out. */
typedef struct CyRegion { u64 epoch; size_t finals, larges; u32 moved, outer; void* extra; i64 count; u64 live, budget, serial; } CyRegion;
#define CY_REGION(name, n) struct { CyRegion r; char* cur[n]; } name
/* A place in the program that has a region: it keeps score whether that pays, and does without for the next `skip` times if not. `used`: units of 64 KB that
   a region of this place held at its end the last time that a collection had come in between, see region_lost() in gc.c. */
typedef struct CySite { i32 score, skip; u32 used; } CySite;
CY_INLINE bool cy_region_wanted(CySite* s) { /* threads may share a site */
  i32 n = __atomic_load_n(&s->skip, __ATOMIC_RELAXED);
  if (n) __atomic_store_n(&s->skip, n - 1, __ATOMIC_RELAXED);
  return !n;
}
CY_INLINE u32 cy_region_used(const CySite* s) { return __atomic_load_n(&s->used, __ATOMIC_RELAXED); }
void cy_region_ready(void); /* before cy_region_enter() when cy_region_used(); there, too, site may be NULL */
void cy_region_enter(CyRegion* r, const u8* classes, u32 n, CySite* site);
void cy_region_leave(CyRegion* r, const u8* classes, u32 n, CySite* site); /* site may be NULL */
/* The same for a call whose result is a text, or a new list of numbers: the result goes on living, and may move */
void cy_region_leave_text(CyS* text, CyRegion* r, const u8* classes, u32 n, CySite* site);
void cy_region_leave_list(void* list, CyRegion* r, const u8* classes, u32 n, CySite* site); /* list: the address of the reference */
void cy_regions_close(void); /* those that are open give nothing back */
void cy_gc_collect(void);
i64 cy_gc_live_bytes(void);   /* live bytes after the last collection */
i64 cy_gc_count(void);        /* number of collections on this thread */
/* Size of the object of this thread that contains the address, header included; 0 when there is none: static memory, or another thread's. */
size_t cy_slot_size(const void* p);

/* ------------------------------------------------------------------ checked arithmetic */

#define CY_ADD(a, b, loc) ({ i64 r_; if (CY_UNLIKELY(__builtin_add_overflow((i64)(a), (i64)(b), &r_))) cy_fail_overflow(loc); r_; })
/* For functions that add up by calling themselves (cgen/tails.rs): is x outside of +-2^61? And their answer when it is. */
#define CY_WIDE(x) ({ i64 w_; CY_UNLIKELY(__builtin_mul_overflow((i64)(x), (i64)4, &w_)); })
#define CY_UNKNOWN ((i64)((u64)1 << 63))
#define CY_SUB(a, b, loc) ({ i64 r_; if (CY_UNLIKELY(__builtin_sub_overflow((i64)(a), (i64)(b), &r_))) cy_fail_overflow(loc); r_; })
#define CY_MUL(a, b, loc) ({ i64 r_; if (CY_UNLIKELY(__builtin_mul_overflow((i64)(a), (i64)(b), &r_))) cy_fail_overflow(loc); r_; })
/* Same, for a sized integer type T */
#define CY_ADDT(T, a, b, loc) ({ T r_; if (CY_UNLIKELY(__builtin_add_overflow(a, b, &r_))) cy_fail_overflow(loc); r_; })
#define CY_SUBT(T, a, b, loc) ({ T r_; if (CY_UNLIKELY(__builtin_sub_overflow(a, b, &r_))) cy_fail_overflow(loc); r_; })
#define CY_MULT(T, a, b, loc) ({ T r_; if (CY_UNLIKELY(__builtin_mul_overflow(a, b, &r_))) cy_fail_overflow(loc); r_; })
/* Range-checked conversion between integer types */
#define CY_CONV(T, v, loc) ({ T r_; if (CY_UNLIKELY(__builtin_add_overflow(v, 0, &r_))) cy_fail_overflow(loc); r_; })

/* v is a copy of the two to four words at p, which were often stored one by one a moment ago: a stack of tuples. If gcc loads
   two of them with one vector instruction, the processor has to wait until both have left its store buffer. So every other word is loaded by
   itself, and gcc must not know that it is the same memory. */
#define CY_WORD_APART(v, p, k) do { u64 w_; memcpy(&w_, (const char*)(p) + 8 * (k), 8); __asm__("" : "+r"(w_)); memcpy((char*)&(v) + 8 * (k), &w_, 8); } while (0)
#define CY_APART(v, p) do { if (sizeof(v) >= 16 && sizeof(v) <= 32) CY_WORD_APART(v, p, 0); if (sizeof(v) >= 24 && sizeof(v) <= 32) CY_WORD_APART(v, p, 2); } while (0)

/* Division rounds down and the rest has the sign of the divisor. For the constant divisors of most programs there is nothing to test: with
   s = -1 for a negative a and 0 otherwise, a ^ s is never negative, and what holds for it holds for a after another ^ s. */
/* Neither negative nor larger than 32 bits, as nearly always: then nothing else has to be tested, and many processors divide 32 bits in half the
   time of 64. */
#define CY_SMALL2(a, b) (((u64)(a) | (u64)(b)) >> 32 == 0)
CY_INLINE i64 cy_floordiv(i64 a, i64 b, const CyLoc* loc) {
  if (__builtin_constant_p(b) && b > 0) {
    if (!(b & (b - 1))) return a >> __builtin_ctzll((u64)b);
    const i64 s = a >> 63, t = a ^ s;
    if (t < 0) __builtin_unreachable();
    return (t / b) ^ s;
  }
  if (CY_LIKELY(CY_SMALL2(a, b))) { if (CY_UNLIKELY(b == 0)) cy_fail_zero_div(loc); return (u32)a / (u32)b; }
  if (CY_UNLIKELY(b == 0)) cy_fail_zero_div(loc);
  if (CY_UNLIKELY(b == -1)) return CY_SUB(0, a, loc);
  i64 q = a / b;
  return q - ((a % b != 0) & ((a ^ b) < 0));
}
CY_INLINE i64 cy_mod(i64 a, i64 b, const CyLoc* loc) {
  if (__builtin_constant_p(b) && b > 0) {
    if (!(b & (b - 1))) return a & (b - 1);
    const i64 s = a >> 63, t = a ^ s;
    if (t < 0) __builtin_unreachable();
    return ((t % b) ^ s) + (b & s);
  }
  if (CY_LIKELY(CY_SMALL2(a, b))) { if (CY_UNLIKELY(b == 0)) cy_fail_zero_mod(loc); return (u32)a % (u32)b; }
  if (CY_UNLIKELY(b == 0)) cy_fail_zero_mod(loc);
  if (CY_UNLIKELY(b == -1)) return 0;
  i64 r = a % b;
  return r + (b & -(i64)((r != 0) & ((r ^ b) < 0)));
}
CY_INLINE u64 cy_udiv(u64 a, u64 b, const CyLoc* loc) {
  if (CY_UNLIKELY(b == 0)) cy_fail_zero_div(loc);
  return !__builtin_constant_p(b) && CY_SMALL2(a, b) ? (u32)a / (u32)b : a / b;
}
CY_INLINE u64 cy_umod(u64 a, u64 b, const CyLoc* loc) {
  if (CY_UNLIKELY(b == 0)) cy_fail_zero_mod(loc);
  return !__builtin_constant_p(b) && CY_SMALL2(a, b) ? (u32)a % (u32)b : a % b;
}
CY_INLINE f64 cy_fdiv(f64 a, f64 b, const CyLoc* loc) { if (CY_UNLIKELY(b == 0.0)) cy_fail_zero_fdiv(loc); return a / b; }
CY_INLINE f64 cy_idiv(f64 a, f64 b, const CyLoc* loc) { if (CY_UNLIKELY(b == 0.0)) cy_fail_zerodiv(loc); return a / b; } /* of two ints that a f64 holds exactly */
CY_INLINE f64 cy_ffloordiv(f64 a, f64 b, const CyLoc* loc) { if (CY_UNLIKELY(b == 0.0)) cy_fail_zero_ffloor(loc);
  f64 r = fmod(a, b), q = (a - r) / b; /* agrees with %, unlike floor(a / b): 1.0 // 0.1 is 9 */
  if (r != 0.0 && (r < 0) != (b < 0)) q -= 1.0;
  if (q == 0.0) return copysign(0.0, a / b);
  f64 t = floor(q);
  return q - t > 0.5 ? t + 1.0 : t;
}
/* int / int, rounded once. Above 2^53 the operands themselves may not be exact as f64. */
static CY_UNUSED CY_COLD f64 cy_truediv_big(i64 a, i64 b) {
  unsigned __int128 n = a < 0 ? -(u64)a : (u64)a;
  u64 d = b < 0 ? -(u64)b : (u64)b;
  if (!n) return b < 0 ? -0.0 : 0.0;
  int s = (n >> 64 ? 0 : 64) + __builtin_clzll((u64)n);
  n <<= s;
  unsigned __int128 q = n / d;
  if (q * d != n) q |= 1;
  f64 r = ldexp((f64)q, -s);
  return (a < 0) != (b < 0) ? -r : r;
}
CY_INLINE f64 cy_truediv(i64 a, i64 b, const CyLoc* loc) {
  if (CY_UNLIKELY(b == 0)) cy_fail_zerodiv(loc);
  const u64 k = (u64)1 << 53;
  if (CY_LIKELY((u64)a + k <= 2 * k && (u64)b + k <= 2 * k)) return (f64)a / (f64)b;
  return cy_truediv_big(a, b);
}
CY_INLINE f64 cy_fmod(f64 a, f64 b, const CyLoc* loc) {
  if (CY_UNLIKELY(b == 0.0)) cy_fail_zero_fmod(loc);
  f64 r = fmod(a, b);
  if (r != 0.0) { if ((r < 0) != (b < 0)) r += b; } else r = copysign(0.0, b);
  return r;
}
i64 cy_ipow(i64 base, i64 exp, const CyLoc* loc);
i64 cy_shl(i64 a, i64 n, const CyLoc* loc);  /* overflow raises */
CY_INLINE i64 cy_shr(i64 a, i64 n, const CyLoc* loc) {
  if (CY_UNLIKELY(n < 0)) cy_raise(CY_E_VALUE, loc, "negative shift count");
  return a >> (n > 63 ? 63 : n);
}
CY_COLD CY_NORET void cy_bad_f2i(f64 v, const CyLoc* loc);
CY_INLINE i64 cy_f2i(f64 v, const CyLoc* loc) { /* truncate; NaN/inf/out of range raise */
  if (CY_UNLIKELY(!(v >= -0x1p63 && v < 0x1p63))) cy_bad_f2i(v, loc);
  return (i64)v;
}
i64 cy_round_i(f64 v, const CyLoc* loc);     /* round half to even */
f64 cy_round_n(f64 v, i64 digits);

/* Python index: negative counts from the end; out of range raises. cy_index_nn: the same when i is known to be >= 0. */
#define CY_INDEX_FNS(NAME, FAIL) \
  CY_INLINE i64 cy_index##NAME(i64 i, i64 len, const CyLoc* loc) { \
    if (CY_UNLIKELY((u64)i >= (u64)len)) { /* one comparison for the usual case; a negative index is the rare one */ \
      if (i >= 0 || i + len < 0) FAIL; \
      i += len; \
    } \
    return i; \
  } \
  CY_INLINE i64 cy_index_nn##NAME(i64 i, i64 len, const CyLoc* loc) { \
    if (CY_UNLIKELY((u64)i >= (u64)len)) FAIL; \
    return i; \
  }
CY_INDEX_FNS(, cy_fail_index(i, len, loc))
CY_INDEX_FNS(_set, cy_fail_index_set(i, len, loc))
CY_INDEX_FNS(_pop, cy_fail_index_pop(i, len, loc))
CY_INDEX_FNS(_tup, cy_fail_index_tup(i, len, loc))
CY_INDEX_FNS(_u8, cy_fail_index_u8(i, len, loc))
CY_INDEX_FNS(_u8set, cy_fail_index_u8set(i, len, loc))
/* memmove for n > 0 bytes that mostly are few: all of them are read before the first is written, so the two places may overlap. */
static inline CY_UNUSED void cy_shift(void* to, const void* from, size_t n) {
  typedef struct { u64 a, b; } Pair;
  char* d = to;
  const char* s = from;
  if (n - 8 <= 8) {
    u64 a, b;
    memcpy(&a, s, 8); memcpy(&b, s + n - 8, 8);
    memcpy(d, &a, 8); memcpy(d + n - 8, &b, 8);
  } else if (n - 16 <= 16) {
    Pair a, b;
    memcpy(&a, s, 16); memcpy(&b, s + n - 16, 16);
    memcpy(d, &a, 16); memcpy(d + n - 16, &b, 16);
  } else if (n - 32 <= 32) {
    Pair a, b, y, z;
    memcpy(&a, s, 16); memcpy(&b, s + 16, 16); memcpy(&y, s + n - 32, 16); memcpy(&z, s + n - 16, 16);
    memcpy(d, &a, 16); memcpy(d + 16, &b, 16); memcpy(d + n - 32, &y, 16); memcpy(d + n - 16, &z, 16);
  } else memmove(d, s, n);
}
/* Python slice resolution. has: bit0 = lo given, bit1 = hi given. Returns the number of elements; *start is the first index. */
i64 cy_slice(i64 len, i64 lo, i64 hi, i64 step, int has, i64* start, const CyLoc* loc);
/* cy_slice for step -1 */
static inline CY_UNUSED i64 cy_slice_back(i64 len, i64 lo, i64 hi, int has, i64* start) {
  if (!(has & 1) || lo >= len) lo = len - 1;
  else if (lo < 0) { lo += len; if (lo < -1) lo = -1; }
  if (!(has & 2)) hi = -1;
  else if (hi < 0) { hi += len; if (hi < -1) hi = -1; }
  else if (hi >= len) hi = len - 1;
  *start = lo;
  return lo > hi ? lo - hi : 0;
}
/* cy_slice for step 1. An empty slice keeps *start = the clamped lo, which is where slice assignment inserts. */
static inline CY_UNUSED i64 cy_slice1(i64 len, i64 lo, i64 hi, int has, i64* start) {
  if (!(has & 1)) lo = 0;
  else if (lo < 0) { lo += len; if (lo < 0) lo = 0; }
  else if (lo > len) lo = len;
  if (!(has & 2)) hi = len;
  else if (hi < 0) hi += len;
  else if (hi > len) hi = len;
  *start = lo;
  return hi > lo ? hi - lo : 0;
}

/* How many bits are set. The C compiler knows this form and writes one instruction where the processor has it; __builtin_popcountll would be a
   call without that. */
CY_INLINE i64 cy_popcount(u64 x) {
  x -= x >> 1 & 0x5555555555555555ull;
  x = (x & 0x3333333333333333ull) + (x >> 2 & 0x3333333333333333ull);
  x = (x + (x >> 4)) & 0x0F0F0F0F0F0F0F0Full;
  return (i64)(x * 0x0101010101010101ull >> 56);
}
CY_INLINE u64 cy_mix(u64 x) { __uint128_t m = (__uint128_t)(x ^ 0x9E3779B97F4A7C15ull) * 0xD6E8FEB86659FD93ull; return (u64)m ^ (u64)(m >> 64); }
CY_INLINE u64 cy_hash_i64(i64 v) { return cy_mix((u64)v); }
CY_INLINE u64 cy_hash_f64(f64 v) { if (v > -9e18 && v < 9e18 && v == (f64)(i64)v) return cy_mix((u64)(i64)v); u64 b; memcpy(&b, &v, 8); return cy_mix(b); }
CY_INLINE u64 cy_hash_combine(u64 a, u64 b) { return cy_mix(a * 31 + b); }

#include "text.h"

/* ------------------------------------------------------------------ I/O (os.c) */

void cy_out(const char* data, i64 len);          /* buffered stdout; one call is atomic across threads */
void cy_out_flush(void);
CY_TEXT(cy_input, CY_S(prompt), CY_V(const CyLoc*, loc))   /* EOF raises EOFError */
typedef struct CyFile { CyObj h; void* impl; } CyFile;
CY_FUNC(CyFile*, cy_open, CY_S(path), CY_S(mode), CY_V(i64, how), CY_V(const CyLoc*, loc)) /* how: 2 broken UTF-8 raises, 4 is left out; + 8 * the ends of lines, see os.c */
CY_TEXT(cy_file_read, CY_V(CyFile*, f), CY_V(i64, n), CY_V(const CyLoc*, loc)) /* n < 0 = everything; n counts characters */
CY_TEXT(cy_file_readline, CY_V(CyFile*, f), CY_V(const CyLoc*, loc)) /* keeps "\n"; "" at EOF */
CyListStr* cy_file_readlines(CyFile* f, const CyLoc* loc);
CY_FUNC(i64, cy_file_write, CY_V(CyFile*, f), CY_S(s), CY_V(const CyLoc*, loc)) /* the number of characters */
CyListU8* cy_file_read_bytes(CyFile* f, i64 n, const CyLoc* loc);
void cy_file_write_bytes(CyFile* f, CyListU8* b, const CyLoc* loc);
void cy_file_flush(CyFile* f, const CyLoc* loc);
void cy_file_close(CyFile* f);                                /* idempotent */
void cy_file_finalize(void* f);
CY_NORET void cy_exit(i64 code);                              /* flushes stdout and files */
extern void (*cy_exit_hook)(void);   /* run by cy_exit, behind the functions of atexit; pybridge.c shuts Python down here */

/* ------------------------------------------------------------------ threads (thread.c, CY_MT only) */

/* A parcel is a self-contained copy of an object graph (cycles and sharing preserved) outside any heap. */
typedef struct CyParcel CyParcel;
CyParcel* cy_pack(const CyObj* root);
typedef CyObj* (*CyOwnCopy)(CyObj*);                          /* o.__deepcopy__(...), or NULL when the class of `o` has none */
CyObj* cy_deep_copy(CyObj* root, CyOwnCopy own);
/* `parallel [f(x) for x in xs]`: the threads put their parcels into the list of the results, which the collector of the first thread may be looking through (gc.c, load_ptr) */
#define CY_ALIAS __attribute__((may_alias))
static inline void cy_put_parcel(void* place, CyParcel* p) { __atomic_store_n((void* CY_ALIAS*)place, (void*)p, __ATOMIC_RELAXED); }
CyObj* cy_unpack(CyParcel* p);                                /* allocates in the current heap and frees the parcel */
typedef CyObj* (*CyTaskFn)(CyObj* args);                      /* returns a boxed result, or NULL for None */
typedef struct CyTask { CyObj h; void* impl; } CyTask;
CyTask* cy_spawn(CyTaskFn fn, CyObj* args);
CyObj* cy_task_join(CyTask* t, const CyLoc* loc);             /* re-raises the task's exception; repeatable */
bool cy_task_done(CyTask* t);
void cy_task_finalize(void* t);
void cy_task_clone(void* copy, const void* src);
typedef struct CyChan { CyObj h; void* impl; } CyChan;
CyChan* cy_chan_new(i64 capacity, const CyLoc* loc);
void cy_chan_send(CyChan* c, CyObj* box, const CyLoc* loc);   /* blocks when full; RuntimeError when closed */
CyObj* cy_chan_recv(CyChan* c);                               /* blocks; NULL when closed and drained */
CyObj* cy_chan_try(CyChan* c);                                /* NULL when nothing is waiting */
i64 cy_chan_len(CyChan* c);                                   /* messages that are waiting at this moment */
void cy_chan_close(CyChan* c);
void cy_chan_finalize(void* c);
void cy_chan_clone(void* copy, const void* src);
/* Calls fn(ctx, lo, hi, chunk) for chunk = 0 .. cy_par_chunks(n)-1 covering [0, n) on a persistent pool, the caller included.
   The chunk count depends only on n. The exception of the lowest failing chunk is re-raised in the caller. Nested calls run inline.
   Objects allocated by a chunk are garbage when it returns. */
typedef void (*CyParFn)(void* ctx, i64 lo, i64 hi, i64 chunk);
i64 cy_par_chunks(i64 n);
void cy_parallel_for(i64 n, CyParFn fn, void* ctx);
void cy_parallel_here(i64 n, CyParFn fn, void* ctx);          /* the same chunks one after the other on this thread */
/* Does the object graph below `root` (NULL: nothing) contain `target`? For parallel loops: true also when the graph is too big to tell. */
bool cy_reaches(const void* root, const void* target);
bool cy_words_reach(const void* value, size_t size, const void* target);
/* Says once for each loop on standard error that its n rounds run in order, and why: `list`, which it writes, is `holder` ("part of 'grid', ..."); NULL: it goes from a negative number
   beyond 0. Not with CYPRA_NOTES=off, and not when the loop would stay on one core anyway. `said`: this piece of code has said it. */
void cy_in_order(u8* said, const CyLoc* loc, i64 n, const char* list, const char* holder);
i64 cy_cpu_count(void);                                       /* threads of a parallel loop, see CYPRA_THREADS */

/* x[r * xr + c] += a[r * ar + k * ak] * y[k * yk + c] for all r < rows, k < inner, c < cols; see blas.c */
void cy_gemm_f32(f32* x, i64 xr, const f32* a, i64 ar, i64 ak, const f32* y, i64 yk, i64 rows, i64 inner, i64 cols);
void cy_gemm_f64(f64* x, i64 xr, const f64* a, i64 ar, i64 ak, const f64* y, i64 yk, i64 rows, i64 inner, i64 cols);
/* The same for parts of lists that must not overlap, with fused operations: for library functions. The places are checked. */
void cy_gemm_lists_f32(f32* x, i64 xn, i64 x0, i64 xr, const f32* a, i64 an, i64 a0, i64 ar, i64 ak, const f32* y, i64 yn, i64 y0, i64 yk, i64 rows, i64 inner, i64 cols);
void cy_gemm_lists_f64(f64* x, i64 xn, i64 x0, i64 xr, const f64* a, i64 an, i64 a0, i64 ar, i64 ak, const f64* y, i64 yn, i64 y0, i64 yk, i64 rows, i64 inner, i64 cols);
/* The same for matrices as lists of rows; false when the loops have to do it, see blas.c */
bool cy_gemm_rows_f32(void* x, i64 r0, i64 r1, i64 c0, i64 c1, const void* a, i64 k0, i64 k1, bool at, const void* y, bool yt, const f32* first);
bool cy_gemm_rows_f64(void* x, i64 r0, i64 r1, i64 c0, i64 c1, const void* a, i64 k0, i64 k1, bool at, const void* y, bool yt, const f64* first);
void cy_sums_f32(f32* x, i64 xr, const f32* a, i64 ar, i64 ak, const f32* y, i64 yk, i64 rows, i64 inner, i64 cols, f32 first);
void cy_sums_f64(f64* x, i64 xr, const f64* a, i64 ar, i64 ak, const f64* y, i64 yk, i64 rows, i64 inner, i64 cols, f64 first);
/* x[r][c] = first + a[r][0] * y[c][0] + a[r][1] * y[c][1] + ... for lists x[r], a[r], y[c], of which the first `inner` numbers count; see dots.c */
i64 cy_dots_len(const void* x, const void* a, i64 rows, const void* y, i64 cols, int whole);
void cy_dots_f32(const void* x, const void* a, i64 rows, const void* y, i64 cols, i64 inner, f32 first);
void cy_dots_f64(const void* x, const void* a, i64 rows, const void* y, i64 cols, i64 inner, f64 first);
void cy_turn_f32(f32* x, i64 xs, const f32* y, i64 ys, i64 rows, i64 cols);
void cy_turn_f64(f64* x, i64 xs, const f64* y, i64 ys, i64 rows, i64 cols);

/* ------------------------------------------------------------------ program entry */

void cy_user_main(void);                         /* emitted by the compiler */
extern int cy_argc; extern char** cy_argv;       /* UTF-8 */
/* Emitted by the compiler: `const CyType cy_types[] = { CY_BUILTIN_TYPES, ...user types... };` */
extern const u32 cy_closure_ptrs[1], cy_list_ptrs[1], cy_zero_ptr[1], cy_text_ptr[1];
#ifdef CY_MT
#define CY_MT_FN(f) f
#else
#define CY_MT_FN(f) 0
#endif
#ifdef CY_PYBRIDGE_H
#define CY_PY_FN(f) f
#else
#define CY_PY_FN(f) 0
#endif
#define CY_BUILTIN_TYPES \
  { "free", CY_LEAF, 0, 0, 0, 0, 0, 0 }, \
  { "pointers", CY_ARRAY, sizeof(void*), 1, cy_zero_ptr, 0, 0, 0 }, \
  { "bytes", CY_LEAF, 0, 0, 0, 0, 0, 0 }, \
  { "function", CY_RECORD, sizeof(CyClosure), 1, cy_closure_ptrs, 0, 0, 0 }, \
  { "File", CY_LEAF, sizeof(CyFile), 0, 0, 0, cy_file_finalize, 0 }, \
  { "Task", CY_LEAF, sizeof(CyTask), 0, 0, 0, CY_MT_FN(cy_task_finalize), CY_MT_FN(cy_task_clone) }, \
  { "Channel", CY_LEAF, sizeof(CyChan), 0, 0, 0, CY_MT_FN(cy_chan_finalize), CY_MT_FN(cy_chan_clone) }, \
  { "list[str]", CY_RECORD, sizeof(CyListStr), 1, cy_list_ptrs, 0, 0, 0 }, \
  { "buf[str]", CY_ARRAY, sizeof(CyS), 1, cy_text_ptr, 0, 0, 0 }, \
  { "list[u8]", CY_RECORD, sizeof(CyListU8), 1, cy_list_ptrs, 0, 0, 0 }, \
  { "buf[u8]", CY_LEAF, 1, 0, 0, 0, 0, 0 }, \
  { "Py", CY_LEAF, 16, 0, 0, 0, CY_PY_FN(cy_py_finalize), 0 }, { "handle", CY_LEAF, sizeof(CyHandle), 0, 0, 0, cy_handle_drop, 0 }, { "owner", CY_LEAF, sizeof(CyOwner), 0, 0, 0, cy_owner_gone, cy_owner_more }, \
  { "?", 0, 0, 0, 0, 0, 0, 0 }, { "?", 0, 0, 0, 0, 0, 0, 0 }

#endif
