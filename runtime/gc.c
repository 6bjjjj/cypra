/* Memory (conservative stack, precise heap, non-moving mark-sweep), exceptions, crash reports and program entry.

   Each thread owns one heap: a contiguous virtual range cut into 64 KB blocks, committed on demand. A small block holds
   slots of one size; larger objects take runs of blocks. Block descriptors and mark bitmaps live in side arrays in the
   same reservation, so resolving any address costs a subtraction, a compare and a multiplication. Nothing is swept
   after a collection: the allocator walks the mark bitmap and zeroes runs of dead slots when it needs them. */
#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include "internal.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#ifdef CY_MT
#include <pthread.h>
#endif
#include <signal.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <ucontext.h>
#include <unistd.h>
#include <unwind.h>
#endif

#ifdef cy_th /* cypra.h reaches the variable through native TLS instead of gcc's emulation */
__attribute__((used, section(".tls$CY"))) CyThread cy_th_tls = { 0 }; /* used: only inline assembly refers to it, which LTO cannot see */
#elif defined(CY_MT)
__thread CyThread cy_th;
#else
CyThread cy_th;
#endif
int cy_argc;
char** cy_argv;
const u32 cy_closure_ptrs[1] = { offsetof(CyClosure, env) };
const u32 cy_list_ptrs[1] = { offsetof(CyListStr, data) };
const u32 cy_zero_ptr[1] = { 0 };
const u32 cy_text_ptr[1] = { 1 };
u64 cy_text_epoch = 1;
bool cy_text_noted;
/* Memory of this heap will be used again. What threads noted about texts belongs to addresses, so it is worth nothing from now on. Most programs
   note nothing, and then this is only a look at a variable that nobody writes to. First the mark, then the epoch: a note from in between is
   either of the old epoch or marked again. */
static inline void next_epoch(void) {
  if (CY_LIKELY(!__atomic_load_n(&cy_text_noted, __ATOMIC_RELAXED))) return;
  __atomic_store_n(&cy_text_noted, false, __ATOMIC_RELAXED);
  __atomic_add_fetch(&cy_text_epoch, 1, __ATOMIC_ACQ_REL);
}

void* cy_alloc_final(size_t size, u32 tid);
void cy_gc_external(size_t bytes);
void cy_deep_free(struct CyDeep* d);
static CY_COLD CY_NORET void fatal(const char* msg);

#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

/* ------------------------------------------------------------------ operating system memory */

#ifdef _WIN32
static void* os_reserve(size_t n) { return VirtualAlloc(NULL, n, MEM_RESERVE, PAGE_READWRITE); }
static bool os_commit(void* p, size_t n) { return VirtualAlloc(p, n, MEM_COMMIT, PAGE_READWRITE) != NULL; }
static void os_decommit(void* p, size_t n) { VirtualFree(p, n, MEM_DECOMMIT); }
static void os_release(void* p, size_t n) { (void)n; VirtualFree(p, 0, MEM_RELEASE); }
#else
static void* os_reserve(size_t n) {
  void* p = mmap(NULL, n, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
  return p == MAP_FAILED ? NULL : p;
}
static bool os_commit(void* p, size_t n) { /* whole pages: some systems have pages of 64 KB, more than the steps of a small heap */
  const uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE), from = (uintptr_t)p & ~(page - 1), to = ((uintptr_t)p + n + page - 1) & ~(page - 1);
  return mprotect((void*)from, to - from, PROT_READ | PROT_WRITE) == 0;
}
static void os_decommit(void* p, size_t n) { madvise(p, n, MADV_DONTNEED); mprotect(p, n, PROT_NONE); }
static void os_release(void* p, size_t n) { munmap(p, n); }
#endif
void* cy_table_room(size_t n) {
  void* p = os_reserve(n);
  if (!p || !os_commit(p, n)) fatal("out of memory");
  return p;
}
const void* cy_table_ready(const void** place, void* mine, size_t n) {
  const void* first = NULL;
  if (__atomic_compare_exchange_n(place, &first, (const void*)mine, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) return mine;
  os_release(mine, n);
  return first;
}

/* ------------------------------------------------------------------ heap layout */

#define BLOCK_SHIFT 16
#define BLOCK ((u64)1 << BLOCK_SHIFT)
#define MARK_WORDS (BLOCK / 16 / 64)       /* one bit per slot, 16-byte slots at worst */
#define NIL 0xFFFFFFFFu
#ifdef CY_LOCKS
enum { LOCKS = 1 }; /* free memory is locked for the address sanitizer, see CY_LOCK in cypra.h */
#else
enum { LOCKS = 0 };
#endif
#define NCUR (CY_NCLASSES + CY_NBARE)      /* the classes that cy_th.cur and .end have; those from CY_NCLASSES on belong to one type each */
#define NCLASSES (NCUR + 6)                /* the extra classes hold 7..2 slots per block */
#define MEDIUM_MAX (BLOCK / 2 - 64)
#define ZERO_CHUNK (16 << 10)              /* zero ahead of the bump pointer in pieces that stay in the L1 cache */
#define NBINS 21
#define BALLAST ((size_t)512 << 10)
#ifndef MAIN_HEAP /* address space to reserve; the tests use smaller values */
#define MAIN_HEAP ((u64)64 << 30)
#define THREAD_HEAP ((u64)16 << 30)
#define MARK_STACK_ENTRIES(nblocks) ((nblocks) * (BLOCK / 128))
#endif

enum { FREE = 0, SMALL, LARGE, CONT, SPARE };

typedef struct Block {
  u32 slot;            /* SMALL: slot size; 0 for every other kind */
  u32 recip;           /* SMALL: ceil(2^32 / slot) */
  u16 limit;           /* SMALL: slots from here on have never held an object of this class */
  u16 nslots;
  u8 kind, cls;
  u8 committed;
  u8 dirty;            /* memory (for SMALL: beyond limit) may be non-zero */
  union {                /* LARGE: recip and limit are its number, see stamp_of(), and cls is LONE or 0 */
    struct { u32 next, tid, bare; };             /* SMALL: next block of the class with free slots; for objects without a header their type
                                                    (else 0) and BARE, or LEAF when they have no references */
    u32 head;                                    /* CONT: first block of the object */
    struct { u32 n, prev, next; } run;           /* FREE: first block of a run; n is also set in the last one */
    struct { u32 n, start; u64 size; } big;      /* LARGE: blocks, offset of the object in the first one, usable bytes */
  };
} Block;
_Static_assert(sizeof(Block) == 32, "block descriptor size");

/* Where the allocator is in the blocks of one class: slots of `block` before `pos` are taken. The blocks of a class form a list that starts at
   `head`, and new ones are added to its end. */
typedef struct Cursor { u32 block, pos, head; } Cursor;

/* What a region has to know about a class that got more slots inside of it: where the cursor and the end of the free memory were before, the
   bytes of all these slots, and the last run of them (start and size). `prev` is the entry before this one for the same class. */
typedef struct Moved { u32 cls, prev, block, pos; char *end, *start; u64 size, bytes; } Moved;
#define MOVED_MAX 4096

struct CyHeap {
  u64 base;                        /* address of block 0 */
  u64 span;                        /* top * BLOCK */
  Block* blocks;
  u64* marks;
  u64* texts;                      /* the same bitmaps for what only a text field leads to, all zero between collections, see visit_text() */
  u64* stack;                      /* mark stack: addresses of objects, see push_array() for arrays */
  size_t sp, stack_ready, stack_max;
  bool overflow;                   /* an object was marked but could not be pushed */
  bool is_main, in_oom, idle;
  u32 highs[4];                    /* the most blocks in use at one time before each of the last collections */
  u32 top;                         /* blocks at or beyond this were free at the last collection and not used since */
  u32 nblocks, ready, committed;   /* capacity; blocks with committed descriptors; committed blocks */
  u32 taken, high;                 /* blocks that are not free, and the most since the last collection */
  u64 recycled;                    /* bytes that regions gave back since the last collection */
  u32 spare;                       /* block set aside so that MemoryError itself can be allocated */
  char* ballast;                   /* memory given back when the heap is exhausted: malloc and the stack need some to handle that */
  bool has_ballast;
  u32 color;
  u32 tight;                       /* collections in a row that were forced by a lack of memory and gained little */
  u32 binmask, bins[NBINS];        /* free runs by log2(length) */
  Cursor at[NCLASSES];
  u32* young;                      /* large objects since the last collection, for regions */
  size_t nyoung, cyoung;
  Moved* moved;                    /* for open regions; the entries of the innermost one start at `region` (NIL: none is open) */
  u32 nmoved, cmoved, region, last[NCLASSES];
  u64 epoch;                       /* changes when open regions can no longer give anything back */
  u64 held;                        /* bytes that the heap held when the program let go of a large part of them, see cy_give_back(); 0 after the next collection */
  u64 usual;                       /* the budget that the last collection has worked out from what is alive, without what `held` adds */
  u64 allocated, budget, min_budget, live, due; /* due: the budget as the last collection has set it, without what a region was granted */
  u64 plain;                       /* of `live`: large objects without references, such as long lists of numbers. Marking them costs nothing. */
  i64 count;
  uintptr_t* finals;               /* objects with finalizers; bit 0 = dead, finalizer pending */
  size_t nfinals, cfinals, pending;
  size_t carried;                  /* bytes that are being carried out of the region that ends, see keep_score() */
  size_t looked, open_at[8];       /* cy_finals_open(): of the first `looked` entries of finals only those in open_at[] held something open */
  u32 nopen_at;
  bool finalizing;
  u32 chunk;                       /* bytes to hand out at a time to the inline allocator */
  u64 stress;                      /* testing aid: CY_GC_STRESS=n collects after every n bytes and wipes dead objects */
  void* reservation;
  size_t reserved;
  char oom_text[80];
#ifndef _WIN32
  void* sigstack;
#endif
};

static inline u32 slot_size(u32 c) {
  if (c >= NCUR) return (u32)(BLOCK / (NCUR + 7 - c)) & ~63u;
  u32 s = (u32)cy_class_size(c);
  /* Breaking up the power-of-two stride keeps equal-sized rows of a matrix from fighting for one cache set. */
  return s >= 2048 ? s + 64 : s;
}
static inline u32 class_of(size_t size) {
  if (size <= CY_SMALL_MAX) return cy_size_class(size);
  u32 k = (u32)(BLOCK / size);
  if (((BLOCK / k) & ~(u64)63) < size) k--;
  return NCUR + 7 - k;
}
/* Large objects have numbers in the order in which they were made. 48 bits are enough for a thousand years. */
static inline u64 stamp_of(const Block* b) { return (u64)b->limit << 32 | b->recip; }
enum { LONE = 1 }; /* only one field or variable leads to the object, see cy_replaced() */
/* What was made just now may be known to somebody that the program text does not show */
static inline void odd(void) { cy_th.odd = ++cy_th.serial; }
static inline u64* marks_of(CyHeap* h, u32 i) { return h->marks + (size_t)i * MARK_WORDS; }
static inline u64* texts_of(CyHeap* h, u32 i) { return h->texts + (size_t)i * MARK_WORDS; }
static inline char* at(CyHeap* h, u64 off) { return (char*)(uintptr_t)(h->base + off); }
static inline u64 load_word(const void* p) { u64 v; memcpy(&v, p, sizeof v); return v; }
/* Atomic because of cy_put_parcel(): other threads fill a list while this one looks through it. The same instruction as an ordinary load. */
static inline void* load_ptr(const void* p) { return __atomic_load_n((void* const CY_ALIAS*)p, __ATOMIC_RELAXED); }

/* Resolves an address to the slot that contains it. */
enum { ARRAY = 1, BARE = 2, LEAF = 4 }; /* bits in the addresses on the mark stack (objects lie on multiples of 8), and Block.bare */
typedef struct Slot { u64 off; u32 block, index, bare; } Slot;
typedef struct Map { u64 base, span; const Block* blocks; } Map; /* the fields of a heap that locate() needs */
static inline __attribute__((always_inline)) bool locate_in(const Map* m, u64 addr, Slot* s) {
  u64 off = addr - m->base;
  if (off >= m->span) return false;
  u32 i = (u32)(off >> BLOCK_SHIFT);
  const Block* b = &m->blocks[i];
  if (CY_LIKELY(b->slot)) {
    u32 k = (u32)(((off & (BLOCK - 1)) * b->recip) >> 32);
    if (k >= b->limit) return false;
    s->block = i; s->index = k; s->bare = b->bare;
    s->off = (off & ~(BLOCK - 1)) + (u64)k * b->slot;
    return true;
  }
  if (b->kind == CONT) b = &m->blocks[i = b->head];
  if (b->kind != LARGE) return false;
  s->block = i; s->index = 0; s->bare = 0;
  s->off = ((u64)i << BLOCK_SHIFT) + b->big.start;
  return off - s->off < b->big.size;
}
static bool locate(CyHeap* h, u64 addr, Slot* s) {
  Map m = { h->base, h->span, h->blocks };
  return locate_in(&m, addr, s);
}
/* The type of the object at o, which lies in block b */
static inline u32 type_of(const Block* b, const void* o) {
  if (b->slot && b->tid) return b->tid;
  u32 tid;
  memcpy(&tid, o, sizeof tid);
  return tid;
}

/* ------------------------------------------------------------------ blocks */

static void put_run(CyHeap* h, u32 i, u32 n) {
  u32 bin = 31 - (u32)__builtin_clz(n);
  Block* b = &h->blocks[i];
  h->blocks[i + n - 1].run.n = n;
  b->run.n = n; b->run.prev = NIL; b->run.next = h->bins[bin];
  if (h->bins[bin] != NIL) h->blocks[h->bins[bin]].run.prev = i;
  h->bins[bin] = i;
  h->binmask |= 1u << bin;
}

static void take_run(CyHeap* h, u32 i) {
  Block* b = &h->blocks[i];
  u32 bin = 31 - (u32)__builtin_clz(b->run.n);
  if (b->run.next != NIL) h->blocks[b->run.next].run.prev = b->run.prev;
  if (b->run.prev != NIL) h->blocks[b->run.prev].run.next = b->run.next;
  else if ((h->bins[bin] = b->run.next) == NIL) h->binmask &= ~(1u << bin);
}

/* How many blocks a long list may want that ends in front of block i: as many as it has. Nobody else should settle right behind it, because
   it would have to be copied to grow. */
static u32 wanted_before(const CyHeap* h, u32 i) {
  if (!i) return 0;
  const Block* b = &h->blocks[i - 1];
  if (b->kind == CONT) b = &h->blocks[b->head];
  return b->kind == LARGE && b->big.n >= 16 ? b->big.n : 0;
}

/* A list that grows step by step and is copied each time touches two to three times the memory it has in the end, and every page that is
   touched for the first time costs half a microsecond on Windows, more than filling it. Addresses cost nothing. So there are ROOM times as many
   untouched ones behind a list of ROOMY blocks or more, when it has to move and when somebody settles behind it. Others go there only when
   there is no other place left, and the last three quarters of the heap have no rooms, so that they stay free for something very large.
   Memory that was touched before costs nothing either, and there is only so much of it: it always comes first. So that it can be found, a free run
   is touched memory with untouched addresses behind it, never the other way round (`apart`), and h->top never sinks below touched memory. */
#define ROOMY 32
#define ROOM 15
static inline bool is_room(const CyHeap* h, u32 i) { return !h->blocks[i].dirty && wanted_before(h, i) >= ROOMY; }
/* Do the free blocks in front of e and those from e on belong to two runs? */
static inline bool apart(const CyHeap* h, u32 e) { return !h->blocks[e - 1].dirty && h->blocks[e].dirty; }

/* A free run of at least `want` blocks, or NIL. ALL_TOUCHED: the first n of them were touched before, which the last one of these tells. */
enum { ALL_TOUCHED, TOUCHED, NO_ROOM, ANY };
static u32 find_run(CyHeap* h, u32 n, u32 want, int which) {
  u32 first = 31 - (u32)__builtin_clz(want);
  for (u32 mask = h->binmask >> first << first; mask; mask &= mask - 1) {
    u32 tries = 64;
    for (u32 i = h->bins[__builtin_ctz(mask)]; i != NIL && tries--; i = h->blocks[i].run.next)
      if (h->blocks[i].run.n >= want && (which == ALL_TOUCHED ? h->blocks[i + n - 1].dirty : h->blocks[i].dirty || which == ANY || (which == NO_ROOM && !is_room(h, i)))) return i;
  }
  return NIL;
}

/* Makes one run of neighbours that `apart` keeps separate: the last resort before the memory is said to be used up. */
static CY_COLD void join_runs(CyHeap* h) {
  for (u32 i = 0; i < h->top;) {
    const Block* b = &h->blocks[i];
    u32 n = b->kind == LARGE ? b->big.n : b->kind == FREE ? b->run.n : 1;
    if (b->kind == FREE && i + n < h->top && h->blocks[i + n].kind == FREE) {
      take_run(h, i);
      while (i + n < h->top && h->blocks[i + n].kind == FREE) { u32 more = h->blocks[i + n].run.n; take_run(h, i + n); n += more; }
      put_run(h, i, n);
    }
    i += n;
  }
}

/* Commits the descriptors and the marks of blocks below n. The marks of a block take 1 KB, and Windows counts what is committed, touched or not: a server
   with a thread for each of 1000 visitors would ask for a gigabyte for marks alone. So the heap of a thread begins with 32 blocks and doubles. */
static bool make_ready(CyHeap* h, u32 n) {
  if (n <= h->ready) return true;
  u32 step = h->is_main ? 1024 : 32;
  while (step < h->ready && step < 1024) step *= 2;
  u32 to = MIN((n + step - 1) & ~(step - 1), h->nblocks);
  const u32 have = MIN((h->ready + 1023) & ~1023u, h->nblocks), want = MIN((to + 1023) & ~1023u, h->nblocks); /* descriptors: whole pages, whatever their size */
  if ((have < want && !os_commit(h->blocks + have, (want - have) * sizeof(Block))) ||
      !os_commit(marks_of(h, h->ready), (to - h->ready) * MARK_WORDS * 8) ||
      !os_commit(texts_of(h, h->ready), (to - h->ready) * MARK_WORDS * 8)) return false;
  h->ready = to;
  return true;
}

/* A heap of some size grows in whole pieces of 2 MB: Linux backs those with one huge page each, which is many times faster than 512 page
   faults. Block 0 lies on such a boundary. */
#define PAGE_BLOCKS ((u32)(2 << 20 >> BLOCK_SHIFT))

static void trim(CyHeap* h, u64 excess, u32 unit);
/* `whole`: may begin before i, at the start of a piece of 2 MB. */
static bool commit_blocks(CyHeap* h, u32 i, u32 n, bool whole) {
  u32 end = i + n, missing = 0;
  /* Free places that nobody could use, because they were too small or somewhere else, go back to the system before new memory comes from there. Otherwise a
     program that makes a few large lists again and again has in the end nearly twice as much as it ever used at one time. */
  for (u32 k = i; k < end; k++) missing += !h->blocks[k].committed;
  const u64 wanted = h->committed + missing, enough = h->taken + n + (h->taken + n) / 8 + PAGE_BLOCKS;
  if (missing && wanted > enough) trim(h, wanted - enough, PAGE_BLOCKS);
  if (whole && h->committed >= PAGE_BLOCKS) while (i % PAGE_BLOCKS && !h->blocks[i].committed && !h->blocks[i - 1].committed) i--; /* free ones, too */
  for (; i < end; i++) {
    if (h->blocks[i].committed) continue;
    const u32 few = h->is_main ? 16 : MIN(MAX(h->committed, 2), 16);
    u32 ahead = MAX(end, i + MIN(MAX(h->committed / 8, few), 256)), stop = i + 1;
    if (h->committed >= PAGE_BLOCKS) ahead = (ahead + PAGE_BLOCKS - 1) & ~(PAGE_BLOCKS - 1);
    ahead = MIN(h->ready, ahead);
    while (stop < ahead && !h->blocks[stop].committed) stop++;
    if (!os_commit(at(h, (u64)i << BLOCK_SHIFT), (u64)(stop - i) << BLOCK_SHIFT)) {
      stop = MIN(stop, end);
      if (!os_commit(at(h, (u64)i << BLOCK_SHIFT), (u64)(stop - i) << BLOCK_SHIFT)) return false;
    }
    h->committed += stop - i;
    for (; i < stop; i++) h->blocks[i].committed = 1;
    i--;
  }
  return true;
}

/* Decommits up to `excess` free blocks, highest first, in pieces of `unit` blocks that lie on multiples of it. */
static void trim(CyHeap* h, u64 excess, u32 unit) {
  for (u32 e = h->ready; e > 0 && excess >= unit;) {
    u32 i = e;
    while (i > 0 && e - i < excess && h->blocks[i - 1].kind == FREE && h->blocks[i - 1].committed) i--;
    u32 lo = (i + unit - 1) & ~(unit - 1), hi = e & ~(unit - 1);
    if (lo < hi) {
      os_decommit(at(h, (u64)lo << BLOCK_SHIFT), (u64)(hi - lo) << BLOCK_SHIFT);
      for (u32 k = lo; k < hi; k++) h->blocks[k].committed = h->blocks[k].dirty = 0;
      h->committed -= hi - lo;
      excess -= hi - lo;
    }
    e = i == e ? e - 1 : i;
  }
}

static inline void take(CyHeap* h, u32 n) { h->taken += n; h->high = MAX(h->high, h->taken); }

/* n contiguous committed blocks, or NIL. With `roomy`, prefers a place where the object can grow later. */
static u32 alloc_blocks(CyHeap* h, u32 n, bool roomy) {
  const u32 airy = h->nblocks / 4 > h->top ? h->nblocks / 4 - h->top : 0; /* so many addresses may still become rooms */
  const u32 want = roomy && n < h->nblocks / 2 ? 2 * n : n;
  const bool stays = roomy && n >= ROOMY && n <= airy / (ROOM + 1);
  u32 i = find_run(h, n, want, ALL_TOUCHED);
  if (i == NIL) i = find_run(h, n, want, TOUCHED);
  if (i == NIL) i = find_run(h, n, stays ? (ROOM + 1) * n : want, NO_ROOM); /* the room of a list that is gone serves the next one */
  if (i == NIL) {
    if (n <= h->nblocks - h->top) {
      u32 left = h->nblocks - h->top - n, room = stays ? ROOM * n : roomy ? MIN(n, left) : 0, wanted = wanted_before(h, h->top);
      u32 gap = wanted >= ROOMY && wanted <= airy / (ROOM + 1) ? MIN(ROOM * wanted, left - room) : n > 1 ? MIN(wanted, (left - room) / 4) : 0;
      if (!make_ready(h, h->top + gap + n + room)) {
        /* Memory is short, and places that are only kept free need marks, too. A free run has its marks already; without one, new addresses for the object alone. */
        if ((i = find_run(h, n, n, ANY)) != NIL || (join_runs(h), i = find_run(h, n, n, ANY)) != NIL) goto run;
        gap = room = 0;
        if (!make_ready(h, h->top + n) && (trim(h, 32, 1), !make_ready(h, h->top + n))) return NIL;
      }
      if (gap) put_run(h, h->top, gap);
      i = h->top + gap;
      h->top = i + n + room;
      h->span = (u64)h->top << BLOCK_SHIFT;
      if (room) put_run(h, i + n, room);
      goto found;
    }
    if ((i = find_run(h, n, n, ANY)) == NIL && (join_runs(h), i = find_run(h, n, n, ANY)) == NIL) return NIL;
  }
run:
  take_run(h, i);
  u32 rest = h->blocks[i].run.n - n, skip = 0;
  if (rest && i && h->blocks[i - 1].slot == 0) skip = n == 1 ? rest : wanted_before(h, i) ? rest / 2 : 0; /* leave space to the large object before, */
  if (skip && h->blocks[i].dirty) { /* but not at the price of new memory */
    const u32 most = MIN(n + rest, 2 * n + 64);
    u32 old = 1;
    while (old < most && h->blocks[i + old].dirty) old++;
    skip = old < n ? 0 : MIN(skip, old - n);
  }
  if (rest > skip) put_run(h, i + skip + n, rest - skip);
  if (skip) put_run(h, i, skip);
  i += skip;
found:
  if (commit_blocks(h, i, n, true)) { take(h, n); return i; }
  trim(h, n + 16, 1); /* the system has no more memory for us: move some here from other free blocks, only for the object */
  if (commit_blocks(h, i, n, false)) { take(h, n); return i; }
  put_run(h, i, n);
  return NIL;
}

/* Zeroes [lo, hi). Blocks from `fresh` on are skipped when known to be clean. */
static void clear_range(CyHeap* h, u64 lo, u64 hi, u32 fresh) {
  while (lo < hi) {
    u32 i = (u32)(lo >> BLOCK_SHIFT);
    u64 e = MIN(hi, (u64)(i + 1) << BLOCK_SHIFT);
    if (i < fresh || h->blocks[i].dirty) {
      while (e < hi && h->blocks[e >> BLOCK_SHIFT].dirty) e = MIN(hi, e + BLOCK);
      memset(at(h, lo), 0, e - lo);
    }
    lo = e;
  }
}

/* ------------------------------------------------------------------ marking */

#define ARRAY_CHUNK 512          /* elements scanned at a time */
#define RING 16

/* What the marker has to know about each type: bit k stands for a reference, or a text, in word k of an object. Arrays, objects with texts
   and those with references beyond the first 64 words have LOOK_UP in type_words: bit 0, where every object that has a header has that. */
#define LOOK_UP ((u64)1)
typedef struct Refs { u64 words, texts; } Refs;
static Refs* type_refs;
static u64* type_words;

static void describe_types(void) {
  type_refs = calloc(cy_type_count, sizeof *type_refs);
  type_words = calloc(cy_type_count, sizeof *type_words);
  if (!type_refs || !type_words) fatal("out of memory");
  for (u32 i = 0; i < cy_type_count; i++) {
    const CyType* t = &cy_types[i];
    Refs* r = &type_refs[i];
    bool special = t->kind == CY_ARRAY;
    for (u32 k = 0; k < t->nptrs; k++) {
      if (t->ptrs[k] < 512) *(t->ptrs[k] & 1 ? &r->texts : &r->words) |= (u64)1 << t->ptrs[k] / 8;
      special |= t->ptrs[k] >= 512 || t->ptrs[k] & 1;
    }
    type_words[i] = !t->nptrs ? 0 : special ? LOOK_UP : r->words;
  }
}
/* The address in a field, or in a text that has its bytes elsewhere. When the second word is 0 the first one may be any number (cgen/enums.rs).
   Such a number must not get here: visit_text() sets a mark without looking further, and what a marked object refers to would be lost. */
static inline __attribute__((always_inline)) const void* load_text(const char* p) {
  i64 b;
  memcpy(&b, p + 8, sizeof b);
  return b > 0 ? load_ptr(p) : NULL;
}
static inline __attribute__((always_inline)) const void* load_ref(const char* o, u32 off) {
  return off & 1 ? load_text(o + (off - 1)) : load_ptr(o + off);
}

/* Marking state in locals, so that the compiler can keep it in registers. */
typedef struct Marker { CyHeap* h; Map map; u64 *marks, *texts; u64 *sp, *end; } Marker;

static inline Marker marker_open(CyHeap* h) {
  return (Marker){ h, { h->base, h->span, h->blocks }, h->marks, h->texts, h->stack + h->sp, h->stack + h->stack_ready };
}
static inline void marker_close(Marker* m) { m->h->sp = (size_t)(m->sp - m->h->stack); }

static CY_COLD u64* grow_stack(CyHeap* h) { /* returns the new end of the usable part */
  size_t n = MIN(h->stack_ready, h->stack_max - h->stack_ready);
  if (n && os_commit(h->stack + h->stack_ready, n * sizeof *h->stack)) h->stack_ready += n;
  else h->overflow = true;
  return h->stack + h->stack_ready;
}
static inline __attribute__((always_inline)) void push(Marker* m, u64 obj) {
  if (CY_UNLIKELY(m->sp == m->end) && (m->end = grow_stack(m->h)) == m->sp) return;
  *m->sp++ = obj;
}
/* Arrays are scanned in chunks: an entry is the number of the next chunk below the marked address of the array. */
static inline __attribute__((always_inline)) void push_array(Marker* m, u64 obj, u64 chunk) {
  if (CY_UNLIKELY(m->end - m->sp < 2) && (m->end = grow_stack(m->h)) - m->sp < 2) return;
  m->sp[0] = chunk; m->sp[1] = obj | ARRAY;
  m->sp += 2;
}

static inline __attribute__((always_inline)) void mark_slot(Marker* m, const Slot* s) {
  u64 *w = m->marks + (size_t)s->block * MARK_WORDS + s->index / 64, bit = (u64)1 << (s->index % 64);
  if (*w & bit) return;
  *w |= bit;
  if (CY_LIKELY(s->bare != LEAF)) push(m, m->map.base + s->off + s->bare);
}
static inline __attribute__((always_inline)) void visit(Marker* m, const void* p) {
  Slot s;
  if (locate_in(&m->map, (u64)(uintptr_t)p, &s)) mark_slot(m, &s);
}
/* The bytes of a text lead nowhere: nobody has to look at them. But an address on the stack may lead to an object that died long ago, or with its region.
   Its old text fields lead to memory that others have got since, and what lies there now may have references. So the slot gets a mark of another
   kind, which keeps it and hides nothing from mark_slot(): whoever really refers to that object has it looked into. */
static inline __attribute__((always_inline)) void visit_text(Marker* m, const char* p) {
  Slot s;
  if (locate_in(&m->map, (u64)(uintptr_t)load_text(p), &s)) m->texts[(size_t)s.block * MARK_WORDS + s.index / 64] |= (u64)1 << (s.index % 64);
}
static inline __attribute__((always_inline)) void visit_field(Marker* m, const char* o, u32 off) {
  if (off & 1) visit_text(m, o + (off - 1)); else visit(m, load_ptr(o + off));
}

static void scan_array(Marker* m, u64 obj, u64 chunk) {
  const char* o = (const char*)(uintptr_t)obj;
  const CyType* t = &cy_types[((const CyObj*)(const void*)o)->tid];
  const Block* b = &m->map.blocks[(obj - m->map.base) >> BLOCK_SHIFT];
  size_t size = t->size, n = ((b->slot ? b->slot : b->big.size) - sizeof(CyObj)) / size;
  size_t first = (size_t)chunk * ARRAY_CHUNK, last = first + ARRAY_CHUNK;
  if (last < n) push_array(m, obj, chunk + 1);
  else last = n;
  const char *p = o + sizeof(CyObj) + first * size, *e = o + sizeof(CyObj) + last * size;
  /* Most texts are short: their second word has its highest bit set, and they lead nowhere (load_text). Several are tested at once. */
  bool texts = t->nptrs > 0;
  for (u32 k = 0; k < t->nptrs; k++) texts &= t->ptrs[k] & 1;
  if (size == 8) for (; p < e; p += 8) visit(m, load_ptr(p));
  else if (size == 16 && t->ptrs[0] == 1) {
    for (; p + 64 <= e; p += 64) {
      if ((i64)(load_word(p + 8) & load_word(p + 24) & load_word(p + 40) & load_word(p + 56)) < 0) continue;
      for (u32 k = 0; k < 64; k += 16) visit_text(m, p + k);
    }
    for (; p < e; p += 16) visit_text(m, p);
  } else if (texts) for (; p < e; p += size) {
    i64 all = -1;
    for (u32 k = 0; k < t->nptrs; k++) all &= (i64)load_word(p + (t->ptrs[k] - 1) + 8);
    if (all >= 0) for (u32 k = 0; k < t->nptrs; k++) visit_text(m, p + (t->ptrs[k] - 1));
  }
  else for (; p < e; p += size) for (u32 k = 0; k < t->nptrs; k++) visit_field(m, p, t->ptrs[k]);
}
static __attribute__((noinline)) void scan_fields(Marker* m, u64 obj) { /* a record with texts, or with references beyond its first 64 words */
  const char* o = (const char*)(uintptr_t)obj;
  const CyType* t = &cy_types[((const CyObj*)(const void*)o)->tid];
  for (u32 k = 0; k < t->nptrs; k++) visit_field(m, o, t->ptrs[k]);
}

static inline __attribute__((always_inline)) void scan_object(Marker* m, u64 obj) {
  const char* o = (const char*)(uintptr_t)(obj & ~(u64)BARE);
  u64 w;
  if (CY_UNLIKELY(obj & BARE)) {
    const Refs* r = &type_refs[m->map.blocks[(obj - m->map.base) >> BLOCK_SHIFT].tid];
    for (u64 t = r->texts; CY_UNLIKELY(t); t &= t - 1) visit_text(m, o + 8 * (size_t)__builtin_ctzll(t));
    w = r->words;
  } else {
    u32 tid;
    memcpy(&tid, o, sizeof tid);
    w = type_words[tid];
    if (CY_UNLIKELY(w & LOOK_UP)) {
      Marker a = *m; /* keeps m out of memory */
      if (cy_types[tid].kind == CY_ARRAY) scan_array(&a, obj, 0);
      else scan_fields(&a, obj);
      m->sp = a.sp; m->end = a.end;
      return;
    }
  }
  for (; w; w &= w - 1) visit(m, load_ptr(o + 8 * (size_t)__builtin_ctzll(w)));
}

/* The ring delays every popped object until its prefetch had time to complete. */
static __attribute__((noinline)) void drain(CyHeap* h) {
  Marker m = marker_open(h);
  u64 *bottom = h->stack, ring[RING];
  u32 r = 0, n = 0;
  for (;;) {
    while (n < RING && m.sp != bottom) {
      u64 obj = *--m.sp;
      if (CY_UNLIKELY(obj & ARRAY)) {
        u64 chunk = *--m.sp;
        Marker a = m;
        scan_array(&a, obj & ~(u64)ARRAY, chunk);
        m.sp = a.sp; m.end = a.end;
        continue;
      }
      __builtin_prefetch((const void*)(uintptr_t)obj);
      ring[(r + n++) % RING] = obj;
    }
    if (!n) break;
    scan_object(&m, ring[r++ % RING]);
    n--;
  }
  marker_close(&m);
}

/* The mark stack could not grow: find marked objects with unmarked children by walking the heap. */
static CY_COLD void recover_overflow(CyHeap* h) {
  while (h->overflow) {
    h->overflow = false;
    for (u32 i = 0; i < h->top; i++) {
      const Block* b = &h->blocks[i];
      if (b->slot && b->bare == LEAF) continue; /* no header to look at, and no references */
      const u64* marks = marks_of(h, i);
      u32 n = b->kind == SMALL ? b->limit : b->kind == LARGE;
      for (u32 k = 0; k < n; k++) {
        if (!(marks[k / 64] >> (k % 64) & 1)) continue;
        Marker m = marker_open(h);
        scan_object(&m, h->base + ((u64)i << BLOCK_SHIFT) + (b->slot ? (u64)k * b->slot + (b->bare & BARE) : b->big.start));
        marker_close(&m);
        drain(h);
      }
    }
  }
}

/* Any word that looks like an address inside a used slot keeps that slot alive. (Under the address sanitizer, too, this reads all of the stack, also
   what lies between the variables.) */
typedef u64 __attribute__((may_alias)) StackWord;
static __attribute__((noinline, no_sanitize_address)) void mark_conservative(CyHeap* h, const char* lo, const char* hi) {
  Marker m = marker_open(h);
  for (lo = (const char*)((uintptr_t)lo & ~(uintptr_t)7); lo + 8 <= hi; lo += 8) {
    /* other threads may be writing their part of a sum there (parallel loops), so it is read in one piece */
    const u64 w = __atomic_load_n((const StackWord*)lo, __ATOMIC_RELAXED);
    Slot s;
    if (locate_in(&m.map, w, &s) && type_of(&h->blocks[s.block], at(h, s.off))) mark_slot(&m, &s);
  }
  marker_close(&m);
}

/* Starts at the frame of this function: on aarch64 the registers that collect() saved lie below its local variables.
   `regs` holds the others and is part of the range. noipa: nobody may conclude that the stack is not read here. */
static CY_NOIPA void mark_stack(CyHeap* h, const CyJmp* regs) {
  /* From here on, not from `regs` on, cy_sweep_stack() has to clear: a word between the two would be read by each collection and never go away. */
  cy_th.low = __builtin_frame_address(0);
  cy_th.low_fiber = cy_th.fiber;
  mark_conservative(h, cy_th.low, cy_th.stack_base);
}

/* ------------------------------------------------------------------ collection */

static u32 count_marks(const u64* m, u32 nslots) {
  u64 sum = 0;
  for (u32 i = 0; i < (nslots + 63) / 64; i++) {
    u64 x = m[i];
    if (!x) continue;
    if (!~x) { sum += 64; continue; }
    x -= (x >> 1) & 0x5555555555555555u;
    x = (x & 0x3333333333333333u) + ((x >> 2) & 0x3333333333333333u);
    sum += (((x + (x >> 4)) & 0x0F0F0F0F0F0F0F0Fu) * 0x0101010101010101u) >> 56;
  }
  return (u32)sum;
}

/* Everything else is clear already: free blocks have no marks, small ones none from their limit on. */
static void clear_marks(CyHeap* h) {
  for (u32 i = 0; i < h->top;) {
    const Block* b = &h->blocks[i];
    if (b->kind == SMALL) memset(marks_of(h, i), 0, (b->limit + 63u) / 64 * 8);
    else if (b->kind == LARGE) marks_of(h, i)[0] = 0;
    i += b->kind == LARGE ? b->big.n : b->kind == FREE ? b->run.n : 1;
  }
}

/* From here on both kinds of marks are the same. */
static void join_marks(CyHeap* h) {
  for (u32 i = 0; i < h->top;) {
    const Block* b = &h->blocks[i];
    const u32 words = b->kind == SMALL ? (b->limit + 63u) / 64 : b->kind == LARGE;
    u64 *m = marks_of(h, i), *t = texts_of(h, i);
    for (u32 k = 0; k < words; k++) if (t[k]) { m[k] |= t[k]; t[k] = 0; }
    i += b->kind == LARGE ? b->big.n : b->kind == FREE ? b->run.n : 1;
  }
}

/* The regions that are open now give nothing back when they end. */
static void close_regions(CyHeap* h) {
  h->epoch++;
  h->nmoved = 0;
  h->region = NIL;
  memset(h->last, 0xFF, sizeof h->last);
}

static void reset_cursors(CyHeap* h) {
  memset(cy_th.cur, 0, sizeof cy_th.cur);
  memset(cy_th.end, 0, sizeof cy_th.end);
  for (u32 c = 0; c < NCLASSES; c++) h->at[c] = (Cursor){ NIL, 0, NIL };
  close_regions(h);
  h->nyoung = 0;
  memset(h->bins, 0xFF, sizeof h->bins);
  h->binmask = 0;
}

#define LIGHT 64 /* a thread with a heap of fewer blocks has no ballast, which would be larger than all the rest */
static void set_aside_spare(CyHeap* h) {
  if (!h->has_ballast && (h->is_main || h->committed >= LIGHT)) h->has_ballast = os_commit(h->ballast, BALLAST);
  if (h->spare != NIL || (h->spare = alloc_blocks(h, 1, false)) == NIL) return;
  h->blocks[h->spare].kind = SPARE;
}

/* Rebuilds the class lists and the free runs from the mark bitmaps. Goes downwards so that lists end up in address
   order. Returns the number of blocks in use. */
static u32 rebuild(CyHeap* h) {
  u32 used = 0, free_end = h->top;
  bool at_top = true;
  h->live = h->plain = 0;
  reset_cursors(h);
  for (u32 e = h->top; e > 0;) {
    u32 i = e - 1, n = 1;
    Block* b = &h->blocks[i];
    if (b->kind == CONT) b = &h->blocks[i = b->head];
    bool alive = false;
    if (b->kind == SMALL) {
      u32 live = count_marks(marks_of(h, i), b->limit);
      if (live) {
        alive = true;
        h->live += (u64)live * b->slot;
        if (live < (u32)b->nslots - b->nslots / 16) { /* a nearly full block is not worth visiting */
          b->next = h->at[b->cls].head;
          h->at[b->cls].head = i;
        }
      }
    } else if (b->kind == LARGE) {
      n = b->big.n;
      alive = marks_of(h, i)[0] & 1;
      if (alive) {
        h->live += b->big.size;
        if (!type_words[type_of(b, (const CyObj*)(const void*)at(h, ((u64)i << BLOCK_SHIFT) + b->big.start))]) h->plain += b->big.size;
      }
    } else if (b->kind == FREE) {
      n = b->run.n;
      i = e - n;
      if (at_top && !h->blocks[i].dirty) h->top = free_end = i;
      else if (e < free_end && apart(h, e)) {
        put_run(h, e, free_end - e);
        free_end = e;
      }
    } else alive = true; /* the spare block */
    if (alive || b->kind != FREE || h->blocks[i].dirty) at_top = false;
    if (alive) {
      if (free_end > e) put_run(h, e, free_end - e);
      free_end = i;
      used += n;
    } else if (b->kind != FREE) {
      for (u32 k = i; k < e; k++) { h->blocks[k].kind = FREE; h->blocks[k].slot = 0; h->blocks[k].dirty = 1; }
    }
    e = i;
  }
  if (free_end > 0) put_run(h, 0, free_end);
  for (u32 c = 0; c < NCLASSES; c++) h->at[c].block = h->at[c].head;
  h->span = (u64)h->top << BLOCK_SHIFT;
  return used;
}

/* An exception ends with the finalizer that raised it: the code that happened to allocate has nothing to do with it. */
static __attribute__((noinline)) void finalize(CyObj* o) {
  CyHandler h;
  if (CY_TRY(h)) { cy_types[o->tid].finalize(o); CY_POP(h); }
}

/* Runs pending finalizers with the heap in a consistent state: a finalizer may allocate, register objects and collect.
   Collections inside a finalizer leave their finds to the loop that is already running. */
static void run_finalizers(CyHeap* h) {
  if (h->finalizing) return;
  h->finalizing = true;
  while (h->pending)
    for (size_t i = h->nfinals; i-- > 0 && h->pending;) {
      uintptr_t o = h->finals[i];
      if (!(o & 1)) continue;
      h->finals[i] = h->finals[--h->nfinals];
      h->pending--;
      h->looked = h->nopen_at = 0; /* an entry that was not looked at may lie here now */
      finalize((CyObj*)(o - 1));
      odd();
    }
  h->finalizing = false;
}

#define FIRST_BUDGET ((u64)1 << 20)
#define FINAL_COST 256 /* an object with a finalizer usually owns more than its own few bytes */

/* Bytes to allocate before the next collection: as much as is live, but at least h->min_budget. When a collection costs
   next to nothing, collect more often: garbage that stays in the inner caches is recycled two to three times faster.
   What it costs depends on the objects that it has to look into: a heap that is nearly all large lists of numbers is cheap whatever its size,
   and its garbage need not wait. (Of a mixed heap everything counts: collecting twice as often there would look at the other half twice as often.)
   `before` was live after the last collection. Where nearly everything that is new survives, the program is building something:
   the next collection would mark all of it again and find nothing, so it comes later. */
static u64 next_budget(const CyHeap* h, u64 stack_bytes, u64 before) {
  if (h->stress) return h->stress;
  u64 live = h->live + (h->nfinals - h->pending) * FINAL_COST, work = live - (h->plain / 8 >= live - h->plain ? h->plain : 0) + stack_bytes;
  u64 cheap = MAX(work * 4, FIRST_BUDGET);
  /* Nearly all of it is numbers and texts, which nobody reads: whatever its size, a collection costs less than new memory for a quarter of it. */
  if (h->plain / 8 >= h->live - h->plain) return MAX(live / 4, MIN(cheap, h->min_budget));
  u64 kept = h->live > before ? (h->live - before) * 100 / MAX(h->allocated, 1) : 0; /* per cent of the new bytes */
  if (kept > 50) live += live * MIN(kept - 50, 40) / 40;
  return MAX(live, MIN(cheap, h->min_budget));
}

/* Makes a use of memory that was freed too early visible at once. */
static CY_COLD void wipe_dead(CyHeap* h) {
  for (u32 i = 0, next; i < h->top; i = next) {
    const Block* b = &h->blocks[i];
    next = i + (b->kind == LARGE ? b->big.n : b->kind == FREE ? b->run.n : 1);
    u32 n = b->kind == SMALL ? b->limit : b->kind == LARGE;
    for (u32 k = 0; k < n; k++) {
      CyObj* o = (CyObj*)(void*)at(h, ((u64)i << BLOCK_SHIFT) + (b->slot ? (u64)k * b->slot : b->big.start));
      if (!type_of(b, o) || marks_of(h, i)[k / 64] >> (k % 64) & 1) continue;
      const size_t size = b->slot ? b->slot : b->big.size;
      CY_UNLOCK(o, size);
      memset(o, 0xDD, size);
      if (!b->slot || !b->tid) o->tid = 0;
      CY_LOCK(o, size);
    }
  }
}

void (*cy_mark_fibers)(CyHeap* h, void (*mark)(CyHeap*, const char* lo, const char* hi));

static __attribute__((noinline)) void wipe_stack(void) { /* what functions that have returned left below this frame */
  char dead[4096];
  memset(dead, 0, sizeof dead);
  __asm__ volatile("" : : "r"(dead) : "memory");
}

static __attribute__((noinline)) void collect(CyHeap* h) {
  CyJmp regs;               /* callee-saved registers, scanned with the rest of the stack */
  cy_setjmp(&regs);
  h->count++;
  next_epoch();
  clear_marks(h);
  h->sp = 0;
  h->overflow = false;
  cy_th.collections++;
  mark_stack(h, &regs);
  mark_conservative(h, (const char*)&cy_th.extra, (const char*)(&cy_th.extra + 1));
  void (*others)(CyHeap*, void (*)(CyHeap*, const char*, const char*)) = __atomic_load_n(&cy_mark_fibers, __ATOMIC_ACQUIRE);
  if (others) others(h, mark_conservative);
  Marker m = marker_open(h);
  if (h->is_main) for (u32 i = 0; i < cy_global_count; i++) visit(&m, load_ref((const char*)((uintptr_t)cy_globals[i] & ~(uintptr_t)1), (uintptr_t)cy_globals[i] & 1));
  marker_close(&m);
  drain(h);
  m = marker_open(h);
  for (size_t i = 0; i < h->nfinals; i++) {
    Slot s;
    if (!locate(h, h->finals[i] & ~(uintptr_t)1, &s)) continue;
    const bool text = texts_of(h, s.block)[s.index / 64] >> (s.index % 64) & 1;
    if (!(h->finals[i] & 1) && !text && !(marks_of(h, s.block)[s.index / 64] >> (s.index % 64) & 1)) { h->finals[i] |= 1; h->pending++; }
    if (h->finals[i] & 1 || text) mark_slot(&m, &s); /* lives until the finalizer has run, with all that it refers to */
  }
  marker_close(&m);
  drain(h);
  if (h->overflow) recover_overflow(h);
  join_marks(h);

  if (h->stress || LOCKS) wipe_dead(h);
  u64 before = h->live;
  u32 used = rebuild(h);
  h->budget = next_budget(h, (u64)((char*)cy_th.stack_base - (char*)&regs), before);
  /* A program that lets go of a tree or a table mostly builds the next one: a collection in the middle of that would mark the first half of it for nothing, and
     without one the heap holds hardly more than it did. */
  h->usual = h->budget;
  if (h->held > h->live && !h->stress) h->budget = MAX(h->budget, (h->held - h->live) / 8 * 9);
  h->due = h->budget;
  h->held = 0;
  h->allocated = 0;
  /* Shrink only when two collections in a row found far more free memory than the next cycle can use, and never below what was in use at one time
     since the last few: a program whose rounds are not all of the same size would touch it again at once. */
  h->highs[h->count % 4] = h->high;
  const u32 high = MAX(MAX(h->highs[0], h->highs[1]), MAX(h->highs[2], h->highs[3]));
  u64 spare = h->committed - used, keep = MAX(high, used + ((h->budget + h->budget / 4) >> BLOCK_SHIFT));
  bool idle = spare << BLOCK_SHIFT > 2 * h->budget + (8 << 20);
  if (idle && h->idle && h->committed > keep) trim(h, h->committed - keep, PAGE_BLOCKS);
  h->idle = idle;
  h->taken = h->high = used;
  h->recycled = 0;
  if (h->stack_ready > (1 << 19)) {
    os_decommit(h->stack + (1 << 19), (h->stack_ready - (1 << 19)) * sizeof *h->stack);
    h->stack_ready = 1 << 19;
  }
  set_aside_spare(h);
  wipe_stack(); /* the marker leaves addresses of all kinds */
  if (h->pending) run_finalizers(h);
}

void cy_gc_collect(void) { collect(cy_th.heap); }
i64 cy_gc_live_bytes(void) { return (i64)cy_th.heap->live; }
i64 cy_gc_count(void) { return cy_th.heap->count; }

/* ------------------------------------------------------------------ allocation */

static CY_COLD CY_NORET void out_of_memory(CyHeap* h, size_t size) {
  if (h->in_oom) fatal("out of memory");
  h->in_oom = true;
  if (h->has_ballast) os_decommit(h->ballast, BALLAST);
  h->has_ballast = false;
  u32 tid = cy_exc_tid[CY_E_MEMORY];
  CyExc* e = cy_alloc(cy_types[tid].size, tid);
  h->in_oom = false;
  int n = snprintf(h->oom_text, sizeof h->oom_text, "out of memory (allocating %llu bytes)", (unsigned long long)size);
  e->message = CY_SL(h->oom_text, (u64)n); /* it lives as long as the heap */
  cy_throw(e, NULL);
}

/* No memory is left. Close to the limit every collection would gain a little less than the one before, and the program would seem
   to hang: give up after some that freed less than a sixteenth of what they had to mark. */
static CY_COLD void reclaim(CyHeap* h, size_t size) {
  h->tight = h->allocated < h->live / 16 ? h->tight + 1 : 0;
  collect(h);
  if (h->tight < 8) return;
  h->tight = 0;
  out_of_memory(h, size);
}

static inline void zero(char* p, size_t n) { /* n is a multiple of 8 */
  if (n > 256) { memset(p, 0, n); return; }
  if (n & 8) { memset(p, 0, 8); p += 8; }
  for (char* e = p + (n & ~(size_t)15); p < e; p += 16) {
    memset(p, 0, 16);
    __asm__("" : "+r"(p)); /* keeps the loop from being turned into a call to memset */
  }
}

/* First index >= i whose bit is set in m ^ flip, at most n. */
static inline u32 next_bit(const u64* m, u32 i, u32 n, u64 flip) {
  if (i >= n) return n;
  u32 w = i / 64;
  u64 x = (m[w] ^ flip) >> (i % 64) << (i % 64);
  while (!x) {
    if (++w * 64 >= n) return n;
    x = m[w] ^ flip;
  }
  return MIN(w * 64 + (u32)__builtin_ctzll(x), n);
}

/* The next run of free slots of class c, zeroed; NULL when memory is exhausted. For a class of objects without headers: their type and size */
static char* next_slots(CyHeap* h, u32 c, u32 tid, u32 size, size_t* bytes) {
  Cursor* a = &h->at[c];
  for (;;) {
    u32 i = a->block, s;
    Block* b = i == NIL ? NULL : &h->blocks[i];
    if (b && (s = next_bit(marks_of(h, i), a->pos, b->nslots, ~(u64)0)) < b->nslots) {
      /* Classes whose slots are padded for cache colouring cannot be bump-allocated: one slot at a time. */
      u32 most = tid || (c < CY_NCLASSES && b->slot == cy_class_size(c)) ? MAX(h->chunk / b->slot, 1) : 1;
      u32 e = next_bit(marks_of(h, i), s + 1, MIN(b->nslots, s + most), 0);
      char* p = at(h, ((u64)i << BLOCK_SHIFT) + (u64)s * b->slot);
      CY_UNLOCK(p, (size_t)(e - s) * b->slot);
      u32 z = b->dirty ? e : MIN(e, b->limit);
      if (s < z) zero(p, (size_t)(z - s) * b->slot);
      if (e > b->limit) b->limit = (u16)e;
      a->pos = e;
      *bytes = (size_t)(e - s) * b->slot;
      return p;
    }
    u32 next = b ? b->next : NIL;
    if (next == NIL) {
      if ((next = alloc_blocks(h, 1, false)) == NIL) {
        if (!h->in_oom || (next = h->spare) == NIL) return NULL;
        h->spare = NIL;
      }
      Block* n = &h->blocks[next];
      n->kind = SMALL; n->cls = (u8)c; n->limit = 0; n->next = NIL;
      n->tid = tid;
      n->bare = !tid ? 0 : cy_types[tid].nptrs ? BARE : LEAF;
      n->slot = tid ? size : slot_size(c);
      n->recip = (u32)(0xFFFFFFFFu / n->slot + 1);
      n->nslots = (u16)(BLOCK / n->slot);
      CY_LOCK(at(h, (u64)next << BLOCK_SHIFT), BLOCK);
      if (b) b->next = next; else a->head = next;
    }
    a->block = next;
    a->pos = 0;
  }
}

/* The first `skip` bytes are not cleared: the caller overwrites them. */
/* Ctrl+C ends a loop that allocates without ever waiting. A function for the signal is not called here: it could change the very list that is growing.
   With fibers their scheduler may be at work, which must not be left in the middle. */
static CY_COLD void look_for_signals(const CyHeap* h) {
  if (cy_signal_here() && !h->finalizing && !h->in_oom && !__atomic_load_n(&cy_sleep_hook, __ATOMIC_RELAXED) && cy_signal_throws()) cy_signal_answer();
}
#define LOOK_FOR_SIGNALS(h) do { if (CY_UNLIKELY(__atomic_load_n(&cy_signals, __ATOMIC_RELAXED) != 0)) look_for_signals(h); } while (0)

static void* alloc_large(CyHeap* h, size_t size, u32 tid, size_t skip, bool roomy) {
  LOOK_FOR_SIGNALS(h);
  u64 n = (size >> BLOCK_SHIFT) + ((size & (BLOCK - 1)) != 0);
  if (n > h->nblocks) out_of_memory(h, size);
  if (h->allocated >= h->budget) collect(h);
  u32 i = alloc_blocks(h, (u32)n, roomy);
  if (i == NIL) {
    reclaim(h, size);
    if ((i = alloc_blocks(h, (u32)n, false)) == NIL) out_of_memory(h, size);
  }
  u64 usable = (size + 63) & ~(u64)63, slack = (n << BLOCK_SHIFT) - usable;
  u32 start = h->color++ * 23 * 64 % 4096; /* visits all 64 offsets of a page, neighbours far apart */
  Block* b = &h->blocks[i];
  u64 off = (u64)i << BLOCK_SHIFT;
  if (start > slack) start = (u32)slack;
  CY_LOCK(at(h, off), n << BLOCK_SHIFT);
  CY_UNLOCK(at(h, off + start), usable);
  clear_range(h, off + start + skip, off + start + usable, 0);
  const u64 stamp = ++cy_th.serial;
  *b = (Block){ .recip = (u32)stamp, .limit = (u16)(stamp >> 32), .kind = LARGE, .committed = 1, .dirty = 1, .big = { (u32)n, start, usable } };
  for (u32 k = i + 1; k < i + n; k++) h->blocks[k] = (Block){ .kind = CONT, .committed = 1, .dirty = 1, .head = i };
  h->allocated += usable;
  if (h->region == NIL) h->nyoung = 0; /* no region will ask */
  if (h->nyoung == h->cyoung) {
    size_t cap = h->cyoung ? h->cyoung * 2 : 16;
    u32* y = realloc(h->young, cap * sizeof *y);
    if (y) { h->young = y; h->cyoung = cap; }
  }
  if (h->nyoung < h->cyoung) h->young[h->nyoung++] = i;
  CyObj* o = (CyObj*)(void*)at(h, off + start);
  o->tid = tid;
  o->flags = 0;
  return o;
}

static inline void add_move(Moved* m, char* start, u64 size, u64 bytes) {
  m->bytes += bytes;
  if (start) { m->start = start; m->size = size; }
}
/* The cursor of class c left `before`; `start` is the new run when there is one that is used up piece by piece. */
static void note_move(CyHeap* h, u32 c, Cursor before, char* start, size_t bytes) {
  u32 k = h->last[c];
  if (k != NIL && k >= h->region) { add_move(&h->moved[k], start, bytes, bytes); return; }
  if (h->nmoved == h->cmoved) {
    u32 cap = h->cmoved ? h->cmoved * 2 : 64;
    Moved* m = cap <= MOVED_MAX ? realloc(h->moved, cap * sizeof *m) : NULL;
    if (!m) { close_regions(h); return; } /* exceptions left thousands of regions: start anew */
    h->moved = m;
    h->cmoved = cap;
  }
  h->moved[h->nmoved] = (Moved){ c, k, before.block, before.pos, c < NCUR ? cy_th.end[c] : NULL, start, start ? bytes : 0, bytes };
  h->last[c] = h->nmoved++;
}

/* A slot of class c, with more behind it for the inline allocator when they are free */
static void* alloc_small(CyHeap* h, u32 c, u32 bare, size_t size) {
  LOOK_FOR_SIGNALS(h);
  if (h->allocated >= h->budget) collect(h);
  size_t bytes, slot = bare ? size : c < CY_NCLASSES ? cy_class_size(c) : 0;
  Cursor before = h->at[c];
  char* p = next_slots(h, c, bare, (u32)size, &bytes);
  if (CY_UNLIKELY(!p)) {
    reclaim(h, size);
    before = h->at[c];
    if (!(p = next_slots(h, c, bare, (u32)size, &bytes))) out_of_memory(h, size);
  }
  h->allocated += bytes;
  bool run = slot && bytes >= 2 * slot;
  if (h->region != NIL) note_move(h, c, before, run ? p : NULL, bytes);
  if (run) { cy_th.cur[c] = p + slot; cy_th.end[c] = p + bytes; CY_LOCK(p + slot, bytes - slot); }
  return p;
}
void* cy_alloc_slow(size_t size, u32 tid) {
  CyHeap* h = cy_th.heap;
  if (size > MEDIUM_MAX) return alloc_large(h, size, tid, 0, false);
  CyObj* o = alloc_small(h, class_of(size), 0, size);
  o->tid = tid;
  CY_LOCK_REST(o, size, cy_slot_size(o), tid);
  return o;
}
/* For an array of numbers whose elements are all written next: a large one keeps what was in the memory. */
void* cy_alloc_unset(size_t size, u32 tid) { return size > MEDIUM_MAX ? alloc_large(cy_th.heap, size, tid, size, false) : cy_alloc(size, tid); }
void* cy_alloc_bare_slow(size_t size, u32 k, u32 tid) { return alloc_small(cy_th.heap, CY_NCLASSES + k, tid, size); }

/* For owners of memory outside the heap: it counts like allocated memory when the time of the next collection is chosen. */
void cy_gc_external(size_t bytes) { cy_th.heap->allocated += bytes; }

u32 cy_finals_where(u32 tid, bool (*is)(const void* obj)) {
  const CyHeap* h = cy_th.heap;
  u32 n = 0;
  for (size_t i = 0; i < h->nfinals; i++) {
    const CyObj* o = (const CyObj*)(h->finals[i] & ~(uintptr_t)1);
    if (o->tid == tid && is(o)) n++;
  }
  return n;
}
/* How many objects with a finalizer of this thread hold something open, as `open` says of one. One that holds nothing open never does so again (a closed file stays closed,
   and so does a handle), so it is not asked a second time: a server asks after every client, and its list has the client of every request since the last collection. */
bool cy_finals_to_ask(void) { const CyHeap* h = cy_th.heap; return h->looked < h->nfinals || h->nopen_at; }
u32 cy_finals_open(bool (*open)(const void* obj)) {
  CyHeap* h = cy_th.heap;
  #define OBJ_(i) ((const void*)(h->finals[i] & ~(uintptr_t)1))
  u32 k = 0, more = 0;
  for (u32 i = 0; i < h->nopen_at; i++) if (open(OBJ_(h->open_at[i]))) h->open_at[k++] = h->open_at[i];
  size_t i = h->looked;
  for (; i < h->nfinals; i++) {
    if (!open(OBJ_(i))) continue;
    if (k == sizeof h->open_at / sizeof *h->open_at) break;
    h->open_at[k++] = i;
  }
  h->looked = i;
  h->nopen_at = k;
  for (; i < h->nfinals; i++) more += open(OBJ_(i)); /* more open ones than are remembered: these are looked at each time */
  #undef OBJ_
  return k + more;
}
void* cy_alloc_final(size_t size, u32 tid) {
  CyHeap* h = cy_th.heap;
  odd();
  h->allocated += FINAL_COST;
  if (h->allocated >= h->budget) collect(h);
  void* p = cy_alloc(size, tid); /* first: finalizers that run in here may register objects, too */
  if (!cy_types[tid].finalize) return p;
  if (h->nfinals == h->cfinals) {
    size_t n = h->cfinals ? h->cfinals * 2 : 16;
    uintptr_t* f = realloc(h->finals, n * sizeof *f);
    if (!f) out_of_memory(h, n * sizeof *f);
    h->finals = f;
    h->cfinals = n;
  }
  h->finals[h->nfinals++] = (uintptr_t)p;
  return p;
}
void cy_handle_drop(void* cell) {
  CyHandle* h = cell;
  void (*f)(void*) = h->free;
  h->free = NULL;
  if (f) f(cell);
}
void* cy_handle(size_t size, void (*free)(void* cell)) {
  CyHandle* h = cy_alloc_final(size, CY_T_HANDLE);
  h->free = free;
  return h;
}
u64 cy_gc_epoch(void) { return cy_th.heap->epoch; }
CyObj* cy_clone(const CyObj* o) {
  const CyType* t = &cy_types[o->tid];
  CyObj* c = t->finalize ? cy_alloc_final(t->size, o->tid) : cy_alloc(t->size, o->tid);
  memcpy(c + 1, o + 1, t->size - sizeof(CyObj));
  __asm__ volatile("" : : "r"(o) : "memory"); /* o stays reachable up to this point */
  return c;
}

/* ------------------------------------------------------------------ regions */

/* Another fiber runs from now on: what it allocates does not belong to the regions that this one has open. */
void cy_regions_close(void) { close_regions(cy_th.heap); odd(); }

/* Clears the stack from here down to where the last collection saw it. A loop that calls this after each collection clears what is below its own frame, the loop
   around it the rest, so a collection costs no more than reading that part of the stack did. The depth was reached before, so there is room for it. */
static __attribute__((noinline)) void wipe_below(size_t n) {
  char dead[n];
  memset(dead, 0, n);
  __asm__ volatile("" : : "r"(dead) : "memory");
}
void cy_sweep_stack(void) {
  char *here = __builtin_frame_address(0), *low = cy_th.low;
  if (!low || low >= here || cy_th.low_fiber != cy_th.fiber) return;
  cy_th.low = here;
  wipe_below((size_t)(here - low));
}
/* Called in front of the next region of such a place: a collection that is due comes before the region opens. */
void cy_region_ready(void) {
  if (cy_th.heap->allocated < cy_th.heap->budget) return;
  wipe_stack();
  collect(cy_th.heap);
}
/* Where the free memory of a class begins is where its next object will be: the first of the region, often the one that all later ones hang on. An open region
   remembers these addresses on the stack, where the collector would take them for references and keep the whole chain. So they lie there inverted. */
static inline char* hidden(char* p) { return (char*)~(uintptr_t)p; }
void cy_region_enter(CyRegion* r, const u8* classes, u32 n, CySite* site) {
  CyHeap* h = cy_th.heap;
  *r = (CyRegion){ h->epoch, h->nfinals, h->nyoung, h->nmoved, h->region, cy_th.extra, h->count, h->live, 0, cy_th.serial };
  const u64 used = site ? (u64)__atomic_load_n(&site->used, __ATOMIC_RELAXED) << BLOCK_SHIFT : 0;
  /* Counted from what was due, not from what is there: an exception that leaves the region does not take back what it was granted, and one such after the other would put
     off the collection for ever. */
  const u64 room = MIN(h->allocated, h->due) + used + used / 4;
  if (CY_UNLIKELY(room > h->budget) && used && !h->stress) { r->budget = h->budget; h->budget = room; }
  h->region = h->nmoved;
  char** cur = (char**)(void*)(r + 1);
  for (u32 k = 0; k < n; k++) cur[k] = hidden(cy_th.cur[classes ? classes[k] : k]);
}

/* The blocks of a large object that is not needed any more become free, together with free neighbours. */
static void free_large(CyHeap* h, u32 i) {
  if (h->blocks[i].kind != LARGE) return;
  u32 e = i + h->blocks[i].big.n;
  h->taken -= h->blocks[i].big.n;
  CY_LOCK(at(h, ((u64)i << BLOCK_SHIFT) + h->blocks[i].big.start), h->blocks[i].big.size);
  h->allocated -= h->blocks[i].big.size;
  for (u32 k = i; k < e; k++) h->blocks[k] = (Block){ .kind = FREE, .committed = 1, .dirty = 1 };
  marks_of(h, i)[0] = 0; /* an object that cy_grow_own() gives back may have lived through a collection, and free blocks have no marks */
  if (e < h->top && h->blocks[e].kind == FREE) { u32 n = h->blocks[e].run.n; take_run(h, e); e += n; }
  if (i > 0 && h->blocks[i - 1].kind == FREE) {
    if (apart(h, i)) { put_run(h, i, e - i); return; }
    i -= h->blocks[i - 1].run.n;
    take_run(h, i);
  }
  put_run(h, i, e - i);
}

/* The same for one that may have been there at the last collection */
static void drop_large(CyHeap* h, u32 i) {
  const Block* b = &h->blocks[i];
  const u64 size = b->big.size;
  if (marks_of(h, i)[0] & 1) {
    h->live -= MIN(h->live, size);
    if (!type_words[type_of(b, at(h, ((u64)i << BLOCK_SHIFT) + b->big.start))]) h->plain -= MIN(h->plain, size);
    h->allocated += size;
  }
  h->allocated = MAX(h->allocated, size);
  free_large(h, i);
}

/* A collection in the middle of a region closes it. Nobody can reach what was made there, all the same: large objects go back now, but for `result`. The small
   ones wait for the next collection, and a program that builds the same tree in every round has two of them in memory then, the last one and the
   new one. So the place in the program remembers how much the region held at its end. All of that is garbage: when what is left is as much as half of what
   was there before, the next collection comes at once and finds little to mark (it comes before the next region opens, not inside of it). And
   the next region of this place may use as much again before a collection interrupts it, which is no more memory than there was already. */
static const char ALL[1];
static CY_COLD void region_lost(CyHeap* h, CyRegion* r, CySite* site, const void* result) {
  if (h->count == r->count || h->stress) return; /* another fiber ran */
  const u64 alive = h->live > r->live ? h->live - r->live : 0, held = alive + h->allocated;
  u64 left = held;
  if (cy_th.odd <= r->serial && result != ALL) {
    Slot s;
    const u32 keep = result && locate(h, (u64)(uintptr_t)result, &s) ? s.block : NIL;
    next_epoch();
    for (u32 i = 0, n; i < h->top; i += n) {
      const Block* b = &h->blocks[i];
      n = b->kind == LARGE ? b->big.n : b->kind == FREE ? b->run.n : 1;
      if (b->kind != LARGE || stamp_of(b) <= r->serial || i == keep) continue;
      if (i + n < h->top && h->blocks[i + n].kind == FREE) n += h->blocks[i + n].run.n; /* it becomes one with what is free behind it */
      left -= MIN(left, b->big.size);
      drop_large(h, i);
    }
  }
  /* What the region really needs shows in what was alive when it was interrupted. So a place whose garbage dies at once is not allowed much more than that, and one that
     builds something large has room for all of it after two or three rounds. */
  if (site) __atomic_store_n(&site->used, (u32)MIN(MIN(held, 4 * alive) >> BLOCK_SHIFT, NIL), __ATOMIC_RELAXED);
  if (left >= ((u64)1 << 20) && left >= r->live / 2) h->budget = 0;
}

/* With CY_GC_STRESS the objects of a region are overwritten instead, and their memory rests until the next collection. */
static CY_COLD void wipe_region(CyHeap* h, const Moved* m) {
  const Cursor* a = &h->at[m->cls];
  u32 i = m->block == NIL ? a->head : m->block, k = m->block == NIL ? 0 : m->pos;
  while (i != NIL && (i != a->block || k < a->pos)) {
    const Block* b = &h->blocks[i];
    if (k >= b->nslots) { i = b->next; k = 0; continue; }
    char* o = at(h, ((u64)i << BLOCK_SHIFT) + (u64)k * b->slot);
    if (!(marks_of(h, i)[k / 64] >> (k % 64) & 1)) { CY_UNLOCK(o, b->slot); memset(o, 0xDD, b->slot); if (!b->tid) ((CyObj*)(void*)o)->tid = 0; CY_LOCK(o, b->slot); }
    k++;
  }
}

/* Gives back what the classes that got new slots in region r used of them. The free memory of a class then starts at cur[], as when the region
   was entered. When all of it would have fitted into the last run, the class stays there instead: a loop around the region would need that run
   every time, and new runs are zeroed as a whole. For an outer region the cursor still moved, so it inherits the entry. */
static u64 undo_moves(CyHeap* h, const CyRegion* r, char** cur, const u8* classes, u32 n) { /* returns the bytes that were used */
  Moved kept[NCLASSES];
  u32 nkept = 0;
  u64 all = 0;
  while (h->nmoved > r->moved) {
    Moved m = h->moved[--h->nmoved];
    u32 c = m.cls, k = c;
    h->last[c] = m.prev;
    if (m.prev != NIL && m.prev >= r->moved) { /* left over from a region inside of this one that an exception ended */
      add_move(&h->moved[m.prev], m.start, m.size, m.bytes);
      continue;
    }
    if (CY_UNLIKELY(h->stress)) { wipe_region(h, &m); kept[nkept++] = m; continue; }
    if (classes) for (k = 0; k < n && classes[k] != c; k++) {}
    char* from = k < n && c < NCUR ? cur[k] : m.end; /* a class that is not in the list loses the rest of its first run */
    u64 last = m.start ? (u64)(cy_th.cur[c] - m.start) : 0, used = (u64)(m.end - from) + m.bytes - m.size + last;
    all += used;
    if (m.start && used <= m.size) {
      zero(m.start, last);
      cy_th.cur[c] = m.start;
      if (k < n) cur[k] = m.start;
      kept[nkept++] = m;
      continue;
    }
    Cursor* a = &h->at[c];
    if (m.block != NIL) { a->block = m.block; a->pos = m.pos; }
    else { a->block = a->head; a->pos = 0; } /* the class had no blocks yet */
    h->allocated -= m.bytes;
    if (c >= NCUR) continue;
    if (from != m.end) zero(from, (size_t)(m.end - from)); /* that run was used up; what follows is cleared when it is used again */
    cy_th.cur[c] = from;
    cy_th.end[c] = m.end;
  }
  h->region = r->outer;
  while (nkept && h->region != NIL) {
    Moved m = kept[--nkept];
    if (m.prev != NIL && m.prev >= h->region) { add_move(&h->moved[m.prev], m.start, m.size, m.bytes); continue; }
    h->last[m.cls] = h->nmoved;
    h->moved[h->nmoved++] = m;
  }
  return all;
}

/* Going in and out takes as long as some allocations. The garbage itself costs little while nearly nothing is live: it stays in the caches, and
   collections are free. The more is live, the more a collection costs, and every byte of garbage brings the next one closer.
   What the call returns is no garbage, and carrying it out means to copy it twice: 1 KB takes a quarter of the time of going in and out. */
static void keep_score(CyHeap* h, CySite* site, u64 freed, u32 n) {
  freed -= MIN(freed, (u64)h->carried);
  u64 need = h->live < ((u64)1 << 20) ? 5000 : n > 8 ? 500 : 160;
  i32 score = __atomic_load_n(&site->score, __ATOMIC_RELAXED) + (i32)MIN(freed * 4 / need, 32) - 4 - (i32)MIN(h->carried >> 10, 32);
  if (score <= -32) {
    __atomic_store_n(&site->skip, 1000, __ATOMIC_RELAXED);
    score = -28; /* one more like that is enough the next time */
  }
  __atomic_store_n(&site->score, MIN(score, 64), __ATOMIC_RELAXED);
}

/* A program whose garbage goes with the regions may never need a collection, and only a collection gives memory back to the system. So when the
   regions have recycled several times what the heap holds, and that is far more than what was alive, the next allocation collects. */
#define RECYCLED ((u64)256 << 20)
static CY_COLD void look_back(CyHeap* h) {
  const u64 holds = (u64)h->committed << BLOCK_SHIFT;
  if (h->recycled < 2 * holds) return;
  h->recycled = 0;
  if (holds > 2 * h->live + (64 << 20)) h->budget = 0;
}

/* `result`: ALL when nothing may go back, because the result is a part of some object */
static void leave_region(CyRegion* r, const u8* classes, u32 n, CySite* site, const void* result) {
  CyHeap* h = cy_th.heap;
  if (h->epoch != r->epoch) { region_lost(h, r, site, result); return; }
  if (r->budget) h->budget = MIN(h->budget, r->budget);
  next_epoch();
  /* What a finalizer may use stays, also when an outer region ends. So does an exception that was raised and caught in here, with its texts: the program
     may still ask for the last one (cys_raised_type()). */
  if (h->nfinals != r->finals || cy_th.extra != r->extra || result == ALL) { h->region = r->outer; return; }
  char** cur = (char**)(void*)(r + 1);
  for (u32 k = 0; k < n; k++) cur[k] = hidden(cur[k]);
  u64 freed = 0;
  if (h->nmoved != r->moved) freed = undo_moves(h, r, cur, classes, n);
  else h->region = r->outer;
  if (CY_UNLIKELY(h->stress)) {
    for (size_t k = r->larges; k < h->nyoung; k++) if (h->blocks[h->young[k]].kind == LARGE) {
      const Block* b = &h->blocks[h->young[k]];
      memset(at(h, ((u64)h->young[k] << BLOCK_SHIFT) + b->big.start + 8), 0xDD, b->big.size - 8);
    }
    return;
  }
  for (u32 k = 0; k < n; k++) {
    char** now = &cy_th.cur[classes ? classes[k] : k];
    if (*now != cur[k]) { zero(cur[k], (size_t)(*now - cur[k])); freed += (u64)(*now - cur[k]); *now = cur[k]; }
    cur[k] = NULL;
  }
  for (size_t k = r->larges; k < h->nyoung; k++) if (h->blocks[h->young[k]].kind == LARGE) { freed += h->blocks[h->young[k]].big.size; free_large(h, h->young[k]); }
  h->nyoung = r->larges;
  if (CY_UNLIKELY((h->recycled += freed) > RECYCLED)) look_back(h);
  if (LOCKS) for (u32 c = 0; c < NCUR; c++) if (cy_th.end[c]) CY_LOCK(cy_th.cur[c], (size_t)(cy_th.end[c] - cy_th.cur[c]));
  if (site) keep_score(h, site, freed, n);
}
void cy_region_leave(CyRegion* r, const u8* classes, u32 n, CySite* site) { leave_region(r, classes, n, site, NULL); }

/* What a region leaves to the program: the object around the address p. A large one stays where it is, a small one is copied, since the memory around it goes back. */
/* size: what to ask for to get such a slot, whole: its bytes. The slots of some classes are larger than their name says, and a list uses all of it. */
typedef struct Moved_out { u32 block; size_t size, whole, at; bool here, bare; } Moved_out;
static bool may_undo(const CyHeap* h, const CyRegion* r) { return h->epoch == r->epoch && h->nfinals == r->finals && cy_th.extra == r->extra; }
static Moved_out look_at(CyHeap* h, const CyRegion* r, const void* p) {
  Slot s;
  Moved_out m = { NIL, 0, 0, 0, false, false };
  if (!locate(h, (u64)(uintptr_t)p, &s)) return m;
  const Block* b = &h->blocks[s.block];
  if (!b->slot) { /* out of the list of those that the region gives back; one that is older is not in it */
    /* Its blocks may have belonged to another object of this region before, which the program gave back: then they are in the list more than once. */
    for (size_t k = r->larges; k < h->nyoung;) {
      if (h->young[k] != s.block) { k++; continue; }
      h->young[k] = h->young[--h->nyoung];
      m.block = s.block;
    }
    return m;
  }
  /* What the last collection has seen is older than the region: it stays where it is. */
  if (marks_of(h, s.block)[s.index / 64] >> (s.index % 64) & 1) return m;
  m.here = true;
  m.bare = b->tid; /* it has no header that says what it is */
  m.at = (size_t)((u64)(uintptr_t)p - h->base - s.off);
  m.whole = b->slot;
  m.size = b->cls < CY_NCLASSES ? cy_class_size(b->cls) : b->slot;
  return m;
}
/* ... it belongs to the region around this one */
static void stays(CyHeap* h, const Moved_out* m) { if (m->block != NIL) h->young[h->nyoung++] = m->block; }
/* A copy of the object whose bytes were saved in `from` */
static char* put_back(const Moved_out* m, const char* from) {
  CyObj head;
  memcpy(&head, from, sizeof head);
  char* o = cy_alloc(m->size, head.tid);
  memcpy(o + sizeof head, from + sizeof head, m->whole - sizeof head);
  ((CyObj*)(void*)o)->flags = head.flags;
  return o + m->at;
}
static __attribute__((noinline)) char* move_small(const Moved_out* m, char* p, CyRegion* r, const u8* classes, u32 n, CySite* site) {
  char from[m->whole];
  memcpy(from, p - m->at, m->whole);
  CyHeap* h = cy_th.heap;
  h->carried = m->whole;
  cy_region_leave(r, classes, n, site);
  h->carried = 0;
  return put_back(m, from);
}
void cy_region_leave_text(CyS* text, CyRegion* r, const u8* classes, u32 n, CySite* site) {
  CyHeap* h = cy_th.heap;
  if ((i64)text->b < 0 || !may_undo(h, r)) { leave_region(r, classes, n, site, (i64)text->b < 0 ? NULL : CY_S_PTR(*text)); return; }
  char* p = (char*)CY_S_PTR(*text);
  const Moved_out m = look_at(h, r, p);
  if (m.here && !m.bare) { text->a = (u64)(uintptr_t)move_small(&m, p, r, classes, n, site); return; }
  if (m.here) { leave_region(r, classes, n, site, ALL); return; }
  cy_region_leave(r, classes, n, site);
  stays(h, &m);
}
void cy_region_leave_list(void* list, CyRegion* r, const u8* classes, u32 n, CySite* site) {
  CyHeap* h = cy_th.heap;
  CyListU8* l;
  memcpy(&l, list, sizeof l);
  Slot s;
  const bool found = l && locate(h, (u64)(uintptr_t)l, &s);
  /* The header may be a part of an object that the call has made (inside.rs), with the elements right behind it: the program looks for them there. */
  if (found && (!h->blocks[s.block].slot || h->blocks[s.block].tid || (u64)(uintptr_t)l != h->base + s.off)) { leave_region(r, classes, n, site, ALL); return; }
  if (!found || !may_undo(h, r)) { leave_region(r, classes, n, site, l ? l->data : NULL); return; }
  const CyListU8 was = *l;
  char* data = (char*)was.data;
  const Moved_out m = look_at(h, r, data);
  const bool whole = m.here && !m.bare && m.at == CY_WHOLE_AT && ((const CyObj*)(void*)data - 1)->flags & CY_FIRST;
  if (m.here && !whole && (m.bare || m.at != sizeof(CyObj))) { leave_region(r, classes, n, site, ALL); return; }
  if (whole) { /* they lie behind a header in one object, mostly behind this one */
    const bool own = data == (char*)l + CY_WHOLE_AT;
    data = move_small(&m, data, r, classes, n, site);
    CyListU8* w = (CyListU8*)(void*)(data - CY_WHOLE_AT);
    w->data = (u8*)data;
    if (own) { memcpy(list, &w, sizeof w); return; }
  } else
  if (m.here) data = move_small(&m, data, r, classes, n, site);
  else { cy_region_leave(r, classes, n, site); stays(h, &m); }
  l = cy_alloc(sizeof *l, was.h.tid);
  l->h.flags = was.h.flags;
  l->data = (u8*)data; l->lenp = was.lenp; l->capp = was.capp;
  memcpy(list, &l, sizeof l);
}

size_t cy_slot_size(const void* p) {
  CyHeap* h = cy_th.heap;
  Slot s;
  if (!locate(h, (u64)(uintptr_t)p, &s)) return 0;
  const Block* b = &h->blocks[s.block];
  return b->slot ? b->slot : b->big.size;
}
size_t cy_usable_size(const void* obj) {
  CyHeap* h = cy_th.heap;
  Slot s;
  if (!locate(h, (u64)(uintptr_t)obj, &s)) return cy_types[((const CyObj*)obj)->tid].size; /* a static object */
  const Block* b = &h->blocks[s.block];
  return b->slot ? b->slot : b->big.size;
}

/* ------------------------------------------------------------------ is one object part of another? */

enum { REACH_MOST = 1 << 20 }; /* objects with references of their own that are looked at */
typedef struct Reach { const char **todo, **seen; size_t n, cap, nseen, mask; bool full; } Reach;
static bool reach_new(Reach* r, const char* o) { /* false when it was seen before */
  if ((r->nseen + 1) * 2 > r->mask) {
    size_t m = r->mask ? r->mask * 2 + 1 : 255;
    const char** s = calloc(m + 1, sizeof *s);
    if (!s || r->nseen >= REACH_MOST) { free(s); r->full = true; return false; }
    for (size_t i = 0; r->seen && i <= r->mask; i++) if (r->seen[i]) {
      size_t k = ((uintptr_t)r->seen[i] >> 4) * 0x9E3779B97F4A7C15ull >> 20 & m;
      while (s[k]) k = (k + 1) & m;
      s[k] = r->seen[i];
    }
    free(r->seen);
    r->seen = s;
    r->mask = m;
  }
  size_t k = ((uintptr_t)o >> 4) * 0x9E3779B97F4A7C15ull >> 20 & r->mask;
  for (; r->seen[k]; k = (k + 1) & r->mask) if (r->seen[k] == o) return false;
  r->seen[k] = o;
  r->nseen++;
  return true;
}
static bool reach_step(Reach* r, const char* p, const char* target) { /* true: found */
  if (p == target) return true;
  /* The unused end of a list holds anything. Static objects lead nowhere. */
  Slot s;
  if (!p || !locate(cy_th.heap, (u64)(uintptr_t)p, &s)) return false;
  p = (const char*)(uintptr_t)(cy_th.heap->base + s.off); /* a list points behind the header of its buffer */
  if (p == target) return true;
  if (!cy_types[type_of(&cy_th.heap->blocks[s.block], p)].nptrs || !reach_new(r, p)) return false;
  if (r->n == r->cap) {
    size_t cap = r->cap ? r->cap * 2 : 256;
    const char** t = realloc(r->todo, cap * sizeof *t);
    if (!t) { r->full = true; return false; }
    r->todo = t;
    r->cap = cap;
  }
  r->todo[r->n++] = p;
  return false;
}
bool cy_reaches(const void* root, const void* target) {
  Reach r = { 0 };
  bool hit = target && reach_step(&r, root, target);
  while (r.n && !hit && !r.full) {
    const char* o = r.todo[--r.n];
    const CyType* t = &cy_types[type_of(&cy_th.heap->blocks[((u64)(uintptr_t)o - cy_th.heap->base) >> BLOCK_SHIFT], o)];
    if (t->kind != CY_ARRAY) {
      for (u32 k = 0; k < t->nptrs && !hit; k++) hit = reach_step(&r, load_ref(o, t->ptrs[k]), target);
      continue;
    }
    size_t n = (cy_usable_size(o) - sizeof(CyObj)) / t->size;
    for (size_t i = 0; i < n && !hit; i++)
      for (u32 k = 0; k < t->nptrs && !hit; k++) hit = reach_step(&r, load_ref(o + sizeof(CyObj) + i * t->size, t->ptrs[k]), target);
  }
  cy_th.reach_full = r.full && !hit;
  hit |= r.full;
  free(r.todo);
  free(r.seen);
  return hit;
}

/* The same for a tuple, struct, enum or optional: every word that is the address of an object counts. That of an object without a header may
   have a mark in its low bits. */
bool cy_words_reach(const void* value, size_t size, const void* target) {
  for (size_t i = 0; i + sizeof(void*) <= size; i += sizeof(void*)) {
    u64 w;
    Slot s;
    memcpy(&w, (const char*)value + i, sizeof w);
    if (locate(cy_th.heap, w, &s) && w - (cy_th.heap->base + s.off) < (s.bare ? 16 : 1) && cy_reaches((const void*)(uintptr_t)w, target)) return true;
  }
  return false;
}

/* The start of the object in heap h that p leads to, or NULL */
const void* cy_object_at(CyHeap* h, const void* p) {
  Slot s;
  return h && locate(h, (u64)(uintptr_t)p, &s) ? at(h, s.off) : NULL;
}

/* Extends a large object into the free blocks that follow it. unset: the new bytes are not cleared. */
static bool extend_large(CyHeap* h, u32 i, size_t size, bool unset) {
  Block* b = &h->blocks[i];
  u64 usable = (size + 63) & ~(u64)63, end = b->big.start + usable;
  u32 old = b->big.n;
  if (end > (u64)old << BLOCK_SHIFT) {
    u64 n = (end + BLOCK - 1) >> BLOCK_SHIFT;
    u32 next = i + old, more = (u32)(n - old);
    if (n > h->nblocks - i) return false;
    u32 free = 0;
    while (free < more && next + free < h->top && h->blocks[next + free].kind == FREE) free += h->blocks[next + free].run.n;
    if (free < more && next + free != h->top) return false;
    if (!make_ready(h, next + more) || !commit_blocks(h, next, more, true)) return false;
    for (u32 k = next; k < next + free;) { u32 run = h->blocks[k].run.n; take_run(h, k); k += run; }
    if (free > more) put_run(h, next + more, free - more);
    if (free < more) {
      h->top = next + more;
      h->span = (u64)h->top << BLOCK_SHIFT;
    }
    take(h, more);
    b->big.n = (u32)n;
  }
  u64 obj = ((u64)i << BLOCK_SHIFT) + b->big.start;
  CY_LOCK(at(h, obj + b->big.size), ((u64)(i + b->big.n) << BLOCK_SHIFT) - obj - b->big.size);
  CY_UNLOCK(at(h, obj + b->big.size), usable - b->big.size);
  if (!unset) clear_range(h, obj + b->big.size, obj + usable, i + old);
  for (u32 k = i + old; k < i + b->big.n; k++) h->blocks[k] = (Block){ .kind = CONT, .committed = 1, .dirty = 1, .head = i };
  h->allocated += usable - b->big.size;
  b->big.size = usable;
  return true;
}

void* cy_grow(void* old, size_t keep_size, size_t new_size) {
  CyHeap* h = cy_th.heap;
  Slot s;
  if (new_size > MEDIUM_MAX) LOOK_FOR_SIGNALS(h); /* as alloc_large() does, which a list that grows where it is does not reach */
  if (locate(h, (u64)(uintptr_t)old, &s)) {
    Block* b = &h->blocks[s.block];
    /* A list that grows where it is uses up the budget, too. But all of its own bytes are alive: a collection for their sake would only read them,
       unless they are numbers, which nobody reads (see next_budget). */
    if (!b->slot && h->allocated >= h->budget + (h->stress || !type_words[type_of(b, old)] ? 0 : b->big.size)) collect(h);
    size_t have = b->slot ? b->slot : b->big.size;
    if (new_size <= have || (!b->slot && new_size < (u64)h->nblocks << BLOCK_SHIFT && extend_large(h, s.block, new_size, false))) {
      memset((char*)old + keep_size, 0, have - keep_size);
      return old;
    }
  }
  u32 tid = ((CyObj*)old)->tid;
  void* p = new_size > MEDIUM_MAX ? alloc_large(h, new_size, tid, keep_size, true) : cy_alloc(new_size, tid);
  return memcpy(p, old, keep_size);
}

/* The same for memory whose address nobody else has: when it is large, others can use the old place at once. A list that grows to 24 MB
   leaves 16 MB behind, and every page that is touched for the first time costs as much as filling it. */
void* cy_grow_own(void* old, size_t keep_size, size_t new_size) {
  void* p = cy_grow(old, keep_size, new_size);
  CyHeap* h = cy_th.heap;
  Slot s;
  if (p != old && locate(h, (u64)(uintptr_t)old, &s) && !h->blocks[s.block].slot) {
    if (h->stress) memset(old, 0xDD, keep_size); /* whoever still reads there is found */
    free_large(h, s.block);
  }
  return p;
}

/* Nobody looks at this object again: when it is large, others can use its place at once. `list`, in a field that no one else shares: the program has let go
   of everything in it, which is probably the largest part of what it had. */
void cy_give_back(void* old) {
  CyHeap* h = cy_th.heap;
  Slot s;
  if (!locate(h, (u64)(uintptr_t)old, &s) || h->blocks[s.block].slot) return;
  const u64 size = h->blocks[s.block].big.size;
  const bool refs = type_words[type_of(&h->blocks[s.block], old)];
  if (h->stress) { memset((char*)old + 8, 0xDD, size - 8); if (refs) return; }
  drop_large(h, s.block);
  /* How much of the new bytes is garbage is not known: no more than the usual budget counts, or rounds with a little more garbage each time would never be collected. */
  if (refs && h->allocated >= h->live / 2 && h->allocated >= ((u64)1 << 20)) { h->held = h->live + MIN(h->allocated, h->usual) + size; h->budget = 0; }
}

enum { SCRATCH = 256 << 10 };
void* cy_scratch(size_t bytes) {
  return bytes < SCRATCH ? malloc(bytes) : (char*)alloc_large(cy_th.heap, bytes + sizeof(CyObj), CY_T_BYTES, bytes + sizeof(CyObj), false) + sizeof(CyObj);
}
void cy_scratch_end(void* p, size_t bytes) {
  if (bytes < SCRATCH) free(p); else cy_give_back((char*)p - sizeof(CyObj));
}

bool cy_replaced(const void* old, const void* now, u64 since) {
  CyHeap* h = cy_th.heap;
  Slot o, n;
  const bool large = now && locate(h, (u64)(uintptr_t)now, &n) && !h->blocks[n.block].slot;
  bool gone = false;
  if (old && locate(h, (u64)(uintptr_t)old, &o) && !h->blocks[o.block].slot && h->blocks[o.block].cls == LONE && !(large && n.block == o.block)) {
    next_epoch();
    cy_give_back(at(h, o.off));
    gone = true;
  }
  if (large) {
    Block* b = &h->blocks[n.block];
    b->cls = since == CY_SURE || (since != CY_SHARED && stamp_of(b) > since && cy_th.odd <= since) ? LONE : 0;
  }
  return gone;
}

/* The same for the buffer of a text, which only the front of has a meaning: what lies behind keep_size is not cleared, so pages that the text
   never reaches are never touched. A text that somebody keeps stays valid: its bytes do not move, and the old place is given back only with `own`.
   Growing where it lies costs nothing, so a buffer from 1 MB on takes an eighth more than it needs there, and new_size only when it has to move. */
void* cy_grow_text(void* old, size_t keep_size, size_t need, size_t new_size, bool own) {
  CyHeap* h = cy_th.heap;
  Slot s;
  bool large = false;
  if (new_size > MEDIUM_MAX) {
    LOOK_FOR_SIGNALS(h);
    if (locate(h, (u64)(uintptr_t)old, &s) && !h->blocks[s.block].slot) {
      if (h->allocated >= h->budget) collect(h);
      const size_t here = need < 1 << 20 ? new_size : need + need / 8;
      if (here < (u64)h->nblocks << BLOCK_SHIFT && extend_large(h, s.block, here, true)) return old;
      large = own;
    }
  }
  void* p = memcpy(new_size > MEDIUM_MAX ? alloc_large(h, new_size, CY_T_BYTES, new_size, true) : cy_alloc(new_size, CY_T_BYTES), old, keep_size);
  if (large) {
    if (h->stress) memset(old, 0xDD, keep_size); /* whoever still reads there is found */
    free_large(h, s.block);
  }
  return p;
}

/* ------------------------------------------------------------------ heap life cycle */

static size_t round_up(size_t n) { return (n + 0xFFFF) & ~(size_t)0xFFFF; }

static CyHeap* heap_new(u64 size, u64 min_budget, bool is_main) {
  enum { ALIGN = 2 << 20, SMALL_PAGES = 4 << 20 };
  for (;; size /= 2) {
    size_t n = size >> BLOCK_SHIFT;
    size_t head = round_up(sizeof(CyHeap)), blocks = round_up(n * sizeof(Block)), marks = round_up(n * MARK_WORDS * 8);
    size_t stack = round_up(MARK_STACK_ENTRIES(n) * sizeof(u64)), total = head + blocks + 2 * marks + stack + ALIGN + n * BLOCK + BALLAST;
    char* p = os_reserve(total);
    if (!p) {
      if (size <= (64 << 20)) fatal("cannot reserve memory");
      continue;
    }
    CyHeap* h = (CyHeap*)(void*)p;
    if (!os_commit(h, head) || !os_commit(p + head + blocks + 2 * marks, 64 << 10)) fatal("out of memory");
    h->reservation = p;
    h->reserved = total;
    h->blocks = (Block*)(void*)(p + head);
    h->marks = (u64*)(void*)(p + head + blocks);
    h->texts = (u64*)(void*)(p + head + blocks + marks);
    h->stack = (u64*)(void*)(p + head + blocks + 2 * marks);
    h->stack_max = stack / sizeof(u64);
    h->stack_ready = (64 << 10) / sizeof(u64); /* recover_overflow() needs some space to make progress */
    h->base = ((u64)(uintptr_t)(p + head + blocks + 2 * marks + stack) + ALIGN - 1) & ~(u64)(ALIGN - 1);
    h->ballast = p + total - BALLAST;
    h->nblocks = (u32)n;
    h->min_budget = min_budget;
    const char* stress = getenv("CY_GC_STRESS");
    if (stress) h->stress = MAX(strtoull(stress, NULL, 10), 1);
    h->due = h->budget = h->stress ? h->stress : FIRST_BUDGET;
    h->chunk = h->stress ? 0 : ZERO_CHUNK;
    h->is_main = is_main;
    h->spare = NIL;
#ifdef MADV_HUGEPAGE
    /* A huge page takes 2 MB from the system for its first byte, more than a small program needs in all. */
    if (n * BLOCK > SMALL_PAGES) madvise(at(h, SMALL_PAGES), n * BLOCK - SMALL_PAGES, MADV_HUGEPAGE);
#endif
    return h;
  }
}

static const CyHeap* main_heap; /* that of the thread that runs the modules */
static void thread_start(void* stack_base, bool is_main) {
  /* The caller's frame may extend above the address it knows. */
#ifdef _WIN32
  stack_base = MAX((char*)stack_base, (char*)((NT_TIB*)NtCurrentTeb())->StackBase);
#elif defined(CY_MT)
  pthread_attr_t a;
  if (!is_main && !pthread_getattr_np(pthread_self(), &a)) {
    void* lo;
    size_t n;
    /* glibc puts the static variables of the thread between the first frame and the top of its memory: those of the runtime alone take 85 KB (tables of hints
       about texts and dicts). The collector has nothing to find there, as on Windows and macOS, where they lie elsewhere; what it must see is marked by name.
       So the stack ends a little above the frame that the thread gave. */
    if (!pthread_attr_getstack(&a, &lo, &n)) stack_base = stack_base && (char*)stack_base + 512 < (char*)lo + n ? (char*)stack_base + 512 : (char*)lo + n;
    pthread_attr_destroy(&a);
  }
#endif
  if (!type_refs) describe_types(); /* the main thread comes first */
  cy_th.handlers = NULL;
  cy_th.extra = NULL;
  CY_STACK((void*)((uintptr_t)stack_base & ~(uintptr_t)7));
  CyHeap* h = cy_th.heap = heap_new(is_main ? MAIN_HEAP : THREAD_HEAP, (u64)(is_main ? 64 : 8) << 20, is_main);
  if (is_main) main_heap = h;
  reset_cursors(h);
  set_aside_spare(h);
#ifdef _WIN32
  ULONG guarantee = 64 << 10; /* room for the stack overflow handler */
  SetThreadStackGuarantee(&guarantee);
#else
  h->sigstack = malloc(64 << 10);
  if (h->sigstack) sigaltstack(&(stack_t){ .ss_sp = h->sigstack, .ss_size = 64 << 10 }, NULL);
#endif
}

void cy_thread_init(void* stack_base) {
  cy_signals_block();
  thread_start(stack_base, false);
}

static void finalize_all(CyHeap* h) {
  for (int round = 0; h->nfinals && round < 10; round++) { /* finalizers may register more */
    for (size_t i = 0; i < h->nfinals; i++) h->finals[i] |= 1;
    h->pending = h->nfinals;
    run_finalizers(h);
  }
  h->nfinals = 0;
}

void cy_thread_destroy(void) {
  CyHeap* h = cy_th.heap;
  if (!h) return;
  finalize_all(h);
  next_epoch();
  cy_deep_free(cy_th.deep);
  free(h->finals);
  free(h->young);
  free(h->moved);
#ifndef _WIN32
  sigaltstack(&(stack_t){ .ss_flags = SS_DISABLE }, NULL);
  free(h->sigstack);
#endif
  os_release(h->reservation, h->reserved);
  memset(&cy_th, 0, sizeof cy_th);
}

/* For the end of a program that uses Python: it gets its objects back. Nothing else is finalized, and the memory stays as it is: tasks that nobody has waited for may
   still read it, and use channels and files. */
void cy_heap_finish(void) {
  CyHeap* h = cy_th.heap;
  for (int round = 0; round < 10; round++) { /* a finalizer may make more of them */
    for (size_t i = 0; i < h->nfinals; i++)
      if (!(h->finals[i] & 1) && ((const CyObj*)h->finals[i])->tid == CY_T_PY) {
        h->finals[i] |= 1;
        h->pending++;
      }
    if (!h->pending) return;
    run_finalizers(h);
  }
}

void cy_heap_reset(void) {
  CyHeap* h = cy_th.heap;
  finalize_all(h);
  next_epoch();
  cy_th.extra = NULL;
  clear_marks(h);
  if (h->spare != NIL) {
    Block* b = &h->blocks[h->spare];
    *b = (Block){ .kind = FREE, .committed = 1, .dirty = b->dirty, .run = { 1, NIL, NIL } };
    h->spare = NIL;
  }
  rebuild(h); /* nothing is marked, so everything becomes free. This happens after every parallel loop: it must not look at free memory block by block. */
  h->taken = h->high = 0;
  h->recycled = h->allocated = 0;
  h->due = h->budget = h->stress ? h->stress : FIRST_BUDGET;
  if (h->committed > 2 * (32 << 20 >> BLOCK_SHIFT)) trim(h, h->committed - (32 << 20 >> BLOCK_SHIFT), PAGE_BLOCKS);
  set_aside_spare(h);
}

/* ------------------------------------------------------------------ setjmp / longjmp */

#if defined(__x86_64__) && defined(_WIN32)
__asm__(
  ".text\n.p2align 4\n.globl cy_setjmp\n.def cy_setjmp; .scl 2; .type 32; .endef\ncy_setjmp:\n"
  "  movq %rbx, 0(%rcx)\n  movq %rbp, 8(%rcx)\n  movq %rdi, 16(%rcx)\n  movq %rsi, 24(%rcx)\n"
  "  movq %r12, 32(%rcx)\n  movq %r13, 40(%rcx)\n  movq %r14, 48(%rcx)\n  movq %r15, 56(%rcx)\n"
  "  leaq 8(%rsp), %rax\n  movq %rax, 64(%rcx)\n  movq (%rsp), %rax\n  movq %rax, 72(%rcx)\n"
  "  movups %xmm6, 80(%rcx)\n  movups %xmm7, 96(%rcx)\n  movups %xmm8, 112(%rcx)\n  movups %xmm9, 128(%rcx)\n"
  "  movups %xmm10, 144(%rcx)\n  movups %xmm11, 160(%rcx)\n  movups %xmm12, 176(%rcx)\n  movups %xmm13, 192(%rcx)\n"
  "  movups %xmm14, 208(%rcx)\n  movups %xmm15, 224(%rcx)\n"
  "  xorl %eax, %eax\n  ret\n"
  ".p2align 4\n.globl cy_longjmp\n.def cy_longjmp; .scl 2; .type 32; .endef\ncy_longjmp:\n"
  "  movq 0(%rcx), %rbx\n  movq 8(%rcx), %rbp\n  movq 16(%rcx), %rdi\n  movq 24(%rcx), %rsi\n"
  "  movq 32(%rcx), %r12\n  movq 40(%rcx), %r13\n  movq 48(%rcx), %r14\n  movq 56(%rcx), %r15\n"
  "  movups 80(%rcx), %xmm6\n  movups 96(%rcx), %xmm7\n  movups 112(%rcx), %xmm8\n  movups 128(%rcx), %xmm9\n"
  "  movups 144(%rcx), %xmm10\n  movups 160(%rcx), %xmm11\n  movups 176(%rcx), %xmm12\n  movups 192(%rcx), %xmm13\n"
  "  movups 208(%rcx), %xmm14\n  movups 224(%rcx), %xmm15\n"
  "  movl %edx, %eax\n  movq 64(%rcx), %rsp\n  jmp *72(%rcx)\n");
#elif defined(__x86_64__)
__asm__(
  ".text\n.p2align 4\n.globl cy_setjmp\n.type cy_setjmp, @function\ncy_setjmp:\n"
  "  movq %rbx, 0(%rdi)\n  movq %rbp, 8(%rdi)\n  movq %r12, 16(%rdi)\n  movq %r13, 24(%rdi)\n"
  "  movq %r14, 32(%rdi)\n  movq %r15, 40(%rdi)\n  leaq 8(%rsp), %rax\n  movq %rax, 48(%rdi)\n"
  "  movq (%rsp), %rax\n  movq %rax, 56(%rdi)\n  xorl %eax, %eax\n  ret\n.size cy_setjmp, .-cy_setjmp\n"
  ".p2align 4\n.globl cy_longjmp\n.type cy_longjmp, @function\ncy_longjmp:\n"
  "  movq 0(%rdi), %rbx\n  movq 8(%rdi), %rbp\n  movq 16(%rdi), %r12\n  movq 24(%rdi), %r13\n"
  "  movq 32(%rdi), %r14\n  movq 40(%rdi), %r15\n  movl %esi, %eax\n  movq 48(%rdi), %rsp\n  jmp *56(%rdi)\n"
  ".size cy_longjmp, .-cy_longjmp\n");
#elif defined(__aarch64__)
__asm__(
  ".text\n.p2align 4\n.globl cy_setjmp\n.type cy_setjmp, %function\ncy_setjmp:\n"
  "  stp x19, x20, [x0]\n  stp x21, x22, [x0, #16]\n  stp x23, x24, [x0, #32]\n  stp x25, x26, [x0, #48]\n"
  "  stp x27, x28, [x0, #64]\n  stp x29, x30, [x0, #80]\n  mov x2, sp\n  str x2, [x0, #96]\n"
  "  stp d8, d9, [x0, #104]\n  stp d10, d11, [x0, #120]\n  stp d12, d13, [x0, #136]\n  stp d14, d15, [x0, #152]\n"
  "  mov w0, #0\n  ret\n.size cy_setjmp, .-cy_setjmp\n"
  ".p2align 4\n.globl cy_longjmp\n.type cy_longjmp, %function\ncy_longjmp:\n"
  "  ldp x19, x20, [x0]\n  ldp x21, x22, [x0, #16]\n  ldp x23, x24, [x0, #32]\n  ldp x25, x26, [x0, #48]\n"
  "  ldp x27, x28, [x0, #64]\n  ldp x29, x30, [x0, #80]\n  ldr x2, [x0, #96]\n  mov sp, x2\n"
  "  ldp d8, d9, [x0, #104]\n  ldp d10, d11, [x0, #120]\n  ldp d12, d13, [x0, #136]\n  ldp d14, d15, [x0, #152]\n"
  "  mov w0, w1\n  ret\n.size cy_longjmp, .-cy_longjmp\n");
#else
#error "unsupported architecture"
#endif

/* ------------------------------------------------------------------ exceptions */

#ifdef CY_MT
/* Set by the first loop that is shared out (cores_rt.h): this file has to do without thread.c, too. */
void (*cy_loop_leave)(const CyHandler* to);
const u32* cy_loop_stop;
#endif
void cy_throw(CyExc* e, const CyLoc* loc) {
  if (loc) e->loc = loc;
  cy_th.extra = e;
  odd();
  CyHandler* h = cy_th.handlers;
  const i32 gens = h ? h->gens : 0;
  if (CY_UNLIKELY(cy_th.gens > gens)) {
    cy_th.gens = gens;
    if (e->h.tid == cy_exc_tid[CY_E_STOPITER]) cy_raise(CY_E_RUNTIME, e->loc, "generator raised StopIteration");
  }
  if (!h) cy_uncaught(e);
#ifdef CY_MT
  if (CY_UNLIKELY(cy_th.sharing)) cy_loop_leave(h); /* cores_rt.h has set it */
#endif
  cy_th.handlers = h->prev;
  cy_th.frames = h->frames;
  cy_th.show_depth = h->show_depth;
  h->exc = e;
  cy_longjmp(&h->jb, 1);
}

/* Levels from CY_SHOWN on of what is being shown. To look through all of them for every object would take forever when there are thousands, so
   a table knows the level of each. An entry counts as long as its level is open and has this object: exceptions, and levels that are over, leave
   entries behind. */
typedef struct CyDeep {
  const void** at;                                 /* by level */
  struct Shown { const void* obj; i32 level; } *table;
  size_t cap, size, used;
} CyDeep;
void cy_deep_free(CyDeep* d) {
  if (d) { free(d->at); free(d->table); }
  free(d);
}
static struct Shown* shown_find(const CyDeep* d, const void* obj) { /* its entry, or an empty one */
  size_t i = (uintptr_t)obj * 0x9E3779B97F4A7C15ull >> 32 & (d->size - 1);
  while (d->table[i].obj && d->table[i].obj != obj) i = (i + 1) & (d->size - 1);
  return &d->table[i];
}
static CY_COLD bool deep_room(CyDeep* d, size_t k) {
  if (k == d->cap) {
    const size_t cap = d->cap ? 2 * d->cap : 256;
    const void** at = realloc(d->at, cap * sizeof *at);
    if (!at) return false;
    d->at = at;
    d->cap = cap;
  }
  if (2 * d->used < d->size) return true;
  size_t size = 512;
  while (size < 4 * (k + 1)) size *= 2;
  struct Shown* t = calloc(size, sizeof *t);
  if (!t) return false;
  free(d->table);
  d->table = t;
  d->size = size;
  for (d->used = 0; d->used < k; d->used++) *shown_find(d, d->at[d->used]) = (struct Shown){ d->at[d->used], (i32)d->used };
  return true;
}
void cy_too_deep(void) { cy_raise(CY_E_RUNTIME, NULL, "maximum recursion depth exceeded: the data is nested too deeply"); }
bool cy_show_deep(const void* obj); /* also in gen.h */
/* For functions of the library that make the text of containers themselves, see bg_show_enter() */
bool cy_show_enter(const void* o) {
  const i32 n = cy_th.show_depth;
  if (n >= CY_SHOWN) return cy_show_deep(o);
  for (i32 i = 0; i < n; i++) if (cy_th.showing[i] == o) return false;
  cy_th.showing[n] = o;
  cy_th.show_depth = n + 1;
  return true;
}
bool cy_show_deep(const void* obj) {
  cy_deep();
  for (i32 i = 0; i < CY_SHOWN; i++) if (cy_th.showing[i] == obj) return false;
  const size_t k = (size_t)(cy_th.show_depth - CY_SHOWN);
  if (!cy_th.deep) cy_th.deep = calloc(1, sizeof(CyDeep));
  CyDeep* d = cy_th.deep;
  if (!d || ((k == d->cap || 2 * d->used >= d->size) && !deep_room(d, k))) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  struct Shown* e = shown_find(d, obj);
  if (e->obj && (size_t)e->level < k && d->at[e->level] == obj) return false;
  d->used += !e->obj;
  *e = (struct Shown){ obj, (i32)k };
  d->at[k] = obj;
  cy_th.show_depth++;
  return true;
}

static CyS formatted(const char* fmt, va_list ap) {
  char small[512], *text = small;
  va_list again;
  va_copy(again, ap);
  int n = vsnprintf(small, sizeof small, fmt, ap);
  if (n >= (int)sizeof small) {
    if ((text = malloc((size_t)n + 1))) vsnprintf(text, (size_t)n + 1, fmt, again);
    else { text = small; n = sizeof small - 1; }
  }
  va_end(again);
  const CyS msg = cy_str_new_lossy(text, MAX(n, 0));
  if (text != small) free(text);
  return msg;
}

static CY_NORET void raise_with(CyExcKind kind, const CyLoc* loc, CyS message, CyS detail) {
  u32 tid = cy_exc_tid[kind];
  CyExc* e = cy_alloc(cy_types[tid].size, tid);
  e->message = message;
  e->detail = detail;
  cy_throw(e, loc);
}

void cy_raise(CyExcKind kind, const CyLoc* loc, const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  const CyS msg = formatted(fmt, ap);
  va_end(ap);
  raise_with(kind, loc, msg, CY_S_EMPTY);
}

void cy_raise_more(CyExcKind kind, const CyLoc* loc, const char* text, const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  const CyS detail = formatted(fmt, ap);
  va_end(ap);
  raise_with(kind, loc, cy_str_z(text), detail); /* text is a constant: nothing is allocated */
}

void cy_fail_index_of(i64 index, i64 len, const CyLoc* loc, const char* text) {
  cy_raise_more(CY_E_INDEX, loc, text, "index %lld, length %lld", (long long)index, (long long)len);
}
void cy_fail_index(i64 index, i64 len, const CyLoc* loc) { cy_fail_index_of(index, len, loc, "list index out of range"); }
void cy_fail_overflow(const CyLoc* loc) { cy_raise(CY_E_OVERFLOW, loc, "integer overflow"); }
void cy_fail_none(const CyLoc* loc) { cy_raise(CY_E_NONE, loc, "value is None"); }
void cy_fail_attr(const char* cls, const char* name, const CyLoc* loc) {
  cy_raise(CY_E_ATTRIBUTE, loc, "'%.*s' object has no attribute '%s'", (int)strcspn(cls, "["), cls, name);
}
void cy_fail_zerodiv(const CyLoc* loc) { cy_raise(CY_E_ZERODIV, loc, "division by zero"); }
#undef CY_FAIL_INDEX
#undef CY_FAIL_ZERO
#define CY_FAIL_INDEX(N, TEXT) void cy_fail_index_##N(i64 index, i64 len, const CyLoc* loc) { cy_fail_index_of(index, len, loc, TEXT); }
#define CY_FAIL_ZERO(N, TEXT) void cy_fail_zero_##N(const CyLoc* loc) { cy_raise(CY_E_ZERODIV, loc, TEXT); }
CY_FAILS(CY_FAIL_INDEX, CY_FAIL_ZERO)

void cy_describe_exc(CyExc* e, CySB* sb) {
  const char* name = cy_types[e->h.tid].name;
  cy_sb_lit(sb, name, (i64)strlen(name));
  const bool text = cy_s_truth(e->message);
  if (text) {
    cy_sb_lit(sb, ": ", 2);
    cy_sb_str(sb, e->message);
  }
  if (cy_s_truth(e->detail)) {
    cy_sb_lit(sb, text ? " (" : ": ", 2);
    cy_sb_str(sb, e->detail);
    if (text) cy_sb_lit(sb, ")", 1);
  }
}

/* ------------------------------------------------------------------ reports */

static void write_stderr(const char* s, size_t n) {
#ifdef _WIN32
  HANDLE f = GetStdHandle(STD_ERROR_HANDLE);
  for (DWORD done; n && WriteFile(f, s, (DWORD)MIN(n, (size_t)1 << 20), &done, NULL) && done; s += done, n -= done) {}
#else
  for (ssize_t done; n && (done = write(2, s, n)) > 0; s += done, n -= (size_t)done) {}
#endif
}

/* Error reports use malloc only: the GC heap may be exhausted or damaged. Without memory they are written piece by piece. */
typedef struct Text { char* p; size_t len, cap; } Text;

static void put(Text* t, const char* s, size_t n) {
  if (t->len + n > t->cap) {
    size_t cap = MAX(t->cap * 2, t->len + n + 1024);
    char* p = realloc(t->p, cap);
    if (!p) {
      write_stderr(t->p, t->len);
      write_stderr(s, n);
      t->len = 0;
      return;
    }
    t->p = p;
    t->cap = cap;
  }
  memcpy(t->p + t->len, s, n);
  t->len += n;
}
static __attribute__((format(gnu_printf, 2, 3))) void putf(Text* t, const char* fmt, ...) {
  char buf[1024];
  va_list ap;
  va_start(ap, fmt);
  int n = vsnprintf(buf, sizeof buf, fmt, ap);
  va_end(ap);
  if (n > 0) put(t, buf, MIN((size_t)n, sizeof buf - 1));
}

static void fatal(const char* msg) {
  Text t = { 0 };
  putf(&t, "fatal: %s\n", msg);
  cy_out_flush();
  write_stderr(t.p, t.len);
  _Exit(1);
}

static FILE* open_source(const char* path) {
#ifdef _WIN32
  WCHAR w[1024];
  return MultiByteToWideChar(CP_UTF8, 0, path, -1, w, 1024) ? _wfopen(w, L"rb") : NULL;
#else
  return fopen(path, "rb");
#endif
}

static u32 decode_utf8(const char** p) {
  const u8* s = (const u8*)*p;
  u32 c = *s++, n = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
  if (n) c &= 0x3Fu >> n;
  for (; n && (*s & 0xC0) == 0x80; n--) c = c << 6 | (*s++ & 0x3F);
  *p = (const char*)s;
  return c;
}
static int char_width(u32 c) {
  if (c < 0x300) return 1;
  if (c < 0x370 || (c >= 0x610 && c <= 0x61A) || (c >= 0x64B && c <= 0x65F) || (c >= 0x200B && c <= 0x200F) ||
      (c >= 0xFE00 && c <= 0xFE0F)) return 0;
  return (c >= 0x1100 && c <= 0x115F) || (c >= 0x2E80 && c <= 0xA4CF) || (c >= 0xAC00 && c <= 0xD7A3) ||
         (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFF00 && c <= 0xFF60) || (c >= 0x1F300 && c <= 0x1FAFF) ||
         (c >= 0x20000 && c <= 0x3FFFD) ? 2 : 1;
}

/* The source line with a caret under column loc->col (1-based, counted in code points). */
static void put_source(Text* t, const CyLoc* loc) {
  FILE* f = open_source(loc->file);
  if (!f) return;
  char line[2048];
  int c = 0;
  for (i32 n = 1; n < loc->line && c != EOF;) if ((c = getc(f)) == '\n') n++;
  bool ok = c != EOF && fgets(line, sizeof line, f);
  fclose(f);
  if (!ok) return;
  line[strcspn(line, "\r\n")] = 0;
  const char* s = line;
  i32 col = loc->col;
  if (!strncmp(s, "\xEF\xBB\xBF", 3)) s += 3; /* a byte order mark is not a column */
  for (; *s == ' ' || *s == '\t'; s++) col--;
  if (!*s) return;
  putf(t, "    ");
  put(t, s, strlen(s));
  put(t, "\n", 1);
  if (col < 1) return;
  putf(t, "    ");
  while (--col > 0 && *s) {
    bool tab = *s == '\t';
    put(t, tab ? "\t" : "  ", tab ? 1 : (size_t)char_width(decode_utf8(&s)));
    if (tab) s++;
  }
  put(t, "^\n", 2);
}

/* Call stack, innermost first: the CyFuncInfo of every function, or the CyLoc of every call when a --debug build recorded them. */
#define MAX_FRAMES 4000000
typedef struct Frames { const void** p; size_t n, cap; const u32* sorted; bool recorded, cut, plain; /* plain: return addresses */ } Frames;

static void push_frame(Frames* f, const void* what) {
  if (f->n == MAX_FRAMES) { f->cut = true; return; }
  if (f->n == f->cap) {
    size_t cap = f->cap ? f->cap * 2 : 256;
    const void** p = realloc(f->p, cap * sizeof *p);
    if (!p) { f->cut = true; return; }
    f->p = p;
    f->cap = cap;
  }
  f->p[f->n++] = what;
}

static int by_address(const void* a, const void* b) {
  uintptr_t x = (uintptr_t)cy_funcs[*(const u32*)a].addr, y = (uintptr_t)cy_funcs[*(const u32*)b].addr;
  return (x > y) - (x < y);
}

/* `start` is where the unwinder says the function begins. Code of the runtime, libraries and split-off cold parts does
   not match an entry and is left out. */
static void add_frame(Frames* f, uintptr_t start) {
  u32 lo = 0, hi = cy_func_count;
  while (lo < hi) {
    u32 mid = lo + (hi - lo) / 2;
    if ((uintptr_t)cy_funcs[f->sorted[mid]].addr < start) lo = mid + 1; else hi = mid;
  }
  if (lo < cy_func_count && (uintptr_t)cy_funcs[f->sorted[lo]].addr == start) push_frame(f, &cy_funcs[f->sorted[lo]]);
}

#ifdef _WIN32
static void walk_stack(Frames* f, CONTEXT* c) {
  while (c->Rip && !f->cut) {
    DWORD64 image, frame, sp = c->Rsp;
    PVOID data;
    RUNTIME_FUNCTION* fn = RtlLookupFunctionEntry(c->Rip, &image, NULL);
    if (f->plain) push_frame(f, (const void*)c->Rip);
    if (fn) {
      if (!f->plain) add_frame(f, image + fn->BeginAddress);
      RtlVirtualUnwind(UNW_FLAG_NHANDLER, image, c->Rip, fn, c, &data, &frame, NULL);
    } else { /* a leaf function: only the return address is on the stack */
      memcpy(&c->Rip, (const void*)c->Rsp, 8);
      c->Rsp += 8;
    }
    if (c->Rsp <= sp) break;
  }
}
static __attribute__((noinline)) void walk_here(Frames* f) {
  CONTEXT c;
  RtlCaptureContext(&c);
  walk_stack(f, &c);
}
#else
static _Unwind_Reason_Code on_frame(struct _Unwind_Context* c, void* arg) {
  uintptr_t pc = _Unwind_GetIP(c);
  if (pc && ((Frames*)arg)->plain) push_frame(arg, (const void*)pc);
  else if (pc) add_frame(arg, (uintptr_t)_Unwind_FindEnclosingFunction((void*)(pc - 1)));
  return ((Frames*)arg)->cut ? _URC_END_OF_STACK : _URC_NO_REASON;
}
static __attribute__((noinline)) void walk_here(Frames* f) { _Unwind_Backtrace(on_frame, f); }
#endif

static const char* put_call(Text* t, const Frames* f, size_t i) { /* returns the name; writes nothing without t */
  const CyLoc* at = f->p[i];
  const CyFuncInfo* fn = f->p[i];
  const char* name = f->recorded ? at->func : fn->name;
  if (t) putf(t, "  in %s (%s:%d)\n", name, f->recorded ? at->file : fn->file, (int)(f->recorded ? at->line : fn->line));
  return name;
}

/* The traceback, outermost call first. A cycle of up to 8 calls that repeats is shown three times, then counted. Of a long
   traceback without such a pattern only both ends are shown. */
static void put_frames(Text* t, const Frames* f, const CyLoc* loc) {
  enum { END = 50 };
  size_t shown = 0;
  putf(t, "Traceback (most recent call last):\n%s", f->cut ? "  ...\n" : "");
  for (size_t i = f->n; i > 0;) {
    if (shown >= END && i > 2 * END) {
      putf(t, "  ... %zu more calls\n", i - END);
      i = END;
    }
    size_t period = 1, reps = 1;
    for (; period <= 8; period++, reps = 1) {
      while (i >= (reps + 1) * period && !memcmp(f->p + i - (reps + 1) * period, f->p + i - period, period * sizeof *f->p)) reps++;
      if (reps > 4) break;
    }
    if (reps <= 4) period = reps = 1;
    for (size_t k = 1; k <= period * MIN(reps, 3); k++, shown++) put_call(t, f, i - k);
    if (reps > 3 && period == 1) putf(t, "  ... repeated %zu more times\n", reps - 3);
    else if (reps > 3) putf(t, "  ... the last %zu calls repeated %zu more times\n", period, reps - 3);
    i -= period * reps;
  }
  /* The failing function itself is missing when it was inlined or raised from its cold part. */
  if (loc && loc->func && (!f->n || strcmp(put_call(NULL, f, 0), loc->func))) {
    i32 line = loc->line;
    for (u32 i = 0; i < cy_func_count; i++)
      if (!strcmp(cy_funcs[i].name, loc->func) && !strcmp(cy_funcs[i].file, loc->file)) line = cy_funcs[i].line;
    putf(t, "  in %s (%s:%d)\n", loc->func, loc->file, (int)line);
  }
}

/* `cypra run` shows the calls that led to an error also without --debug. It names a file in CYPRA_CALLS, gets the place of the error and
   the addresses of the calls as they are in the program file, innermost first, and finds the lines of the source itself. */
static char* calls_file;
static void take_calls_file(void) { /* at the start: neither the program nor what it starts shall see the variable */
#ifdef _WIN32
  WCHAR w[1024];
  const DWORD n = GetEnvironmentVariableW(L"CYPRA_CALLS", w, 1024);
  if (!n || n >= 1024 || !(calls_file = malloc(sizeof w))) return;
  memcpy(calls_file, w, sizeof w);
  SetEnvironmentVariableW(L"CYPRA_CALLS", NULL);
#else
  const char* s = cy_getenv("CYPRA_CALLS");
  if (!s || !(calls_file = strdup(s))) return;
  unsetenv("CYPRA_CALLS");
#endif
}
static bool give_calls(const CyLoc* loc) {
  if (!calls_file) return false;
#ifdef _WIN32
  extern const char __ImageBase[];
  const uintptr_t base = (uintptr_t)__ImageBase;
  FILE* out = _wfopen((const WCHAR*)(const void*)calls_file, L"wb");
#elif defined(__linux__)
  extern const char __executable_start[];
  const uintptr_t base = __executable_start[16] == 3 /* ET_DYN */ ? (uintptr_t)__executable_start : 0;
  FILE* out = fopen(calls_file, "wb");
#else
  const uintptr_t base = 0;
  FILE* out = NULL;
#endif
  if (!out) return false;
  if (loc) fprintf(out, "at %d %s\n", (int)loc->line, loc->file);
  Frames f = { .plain = true };
  walk_here(&f);
  for (size_t i = 0; i < f.n; i++) {
    if (f.n > 400 && i == 200) i = f.n - 200;
    fprintf(out, "%llx\n", (unsigned long long)((uintptr_t)f.p[i] - base));
  }
  return fclose(out) == 0;
}

static u32* sort_funcs(void) {
  u32* order = cy_func_count ? malloc(cy_func_count * sizeof *order) : NULL;
  if (!order) return NULL;
  for (u32 i = 0; i < cy_func_count; i++) order[i] = i;
  qsort(order, cy_func_count, sizeof *order, by_address);
  return order;
}

void cy_uncaught(CyExc* e) {
  if (cy_exc_tid[CY_E_EXIT] && cy_isinstance(e, cy_exc_tid[CY_E_EXIT])) {
    const struct { CyExc base; i64 status, kind; }* x = (void*)e; /* class SystemExit in std/prelude.cyp */
    if (x->kind > 2) {
      Text t = { 0 };
      put(&t, CY_S_DATA(e->message), (size_t)cy_s_size(e->message));
      put(&t, "\n", 1);
      cy_out_flush();
      write_stderr(t.p, t.len);
    }
    cy_exit(x->status);
  }
  cy_signals_end(true); /* not while the report is made */
  Text t = { 0 };
  Frames f = { .recorded = cy_th.frames != NULL };
  for (const CyFrame* c = cy_th.frames; c && !f.cut; c = c->prev) if (c->at) push_frame(&f, c->at);
  if (!f.recorded && (f.sorted = sort_funcs())) walk_here(&f);
  if (f.recorded || f.sorted) put_frames(&t, &f, e->loc);
  if (e->loc) {
    putf(&t, "%s:%d:%d:\n", e->loc->file, (int)e->loc->line, (int)e->loc->col);
    put_source(&t, e->loc);
  }
  putf(&t, "%s", cy_types[e->h.tid].name);
  const bool plain = !cy_th.frames && !cy_func_count, calls = plain && e->loc && e->loc->func && e->loc->func[0] != '<';
  if (cy_s_truth(e->message)) {
    put(&t, ": ", 2);
    put(&t, CY_S_DATA(e->message), (size_t)cy_s_size(e->message));
  }
  if (cy_s_truth(e->detail)) {
    const bool more = cy_s_truth(e->message);
    put(&t, more ? " (" : ": ", 2);
    put(&t, CY_S_DATA(e->detail), (size_t)cy_s_size(e->detail));
    if (more) put(&t, ")", 1);
  }
  put(&t, "\n", 1);
  const bool given = (calls || (plain && !e->loc)) && give_calls(e->loc);
  if (calls && !given && !cy_getenv("CYPRA_REPL")) putf(&t, "hint: run it with --debug to see the calls that led here\n");
  cy_out_flush();
  write_stderr(t.p, t.len);
  cy_signals_end(false); /* the threads that have to be finished may take for ever */
  cy_exit(e->h.tid == cy_exc_tid[CY_E_INTERRUPT] ? CY_INTERRUPTED : 1);
}

static const char overflow_text[] =
  "RecursionError: stack overflow\n"
  "hint: a function calls itself too deeply; check the condition that ends the recursion, or use a loop\n";

/* ------------------------------------------------------------------ crash handlers */

#ifdef CY_MT
/* A thread that does rounds of a shared loop (cores_rt.h) can be sent back to where they began, cy_th.chunk, in the middle of anything: with 3 when its stack
   is full, and with 2 when nobody needs them any more. `context` holds its registers: it goes on in cy_longjmp(&chunk->jb, why). */
static bool send_back(void* context, const CyHandler* chunk, int why) {
#if defined(_WIN32) && defined(__x86_64__)
  CONTEXT* c = context;
  c->Rcx = (uintptr_t)&chunk->jb;
  c->Rdx = (DWORD64)why;
  c->Rip = (uintptr_t)cy_longjmp;
#elif defined(__linux__) && defined(__x86_64__)
  greg_t* r = ((ucontext_t*)context)->uc_mcontext.gregs;
  r[REG_RDI] = (greg_t)(uintptr_t)&chunk->jb;
  r[REG_RSI] = why;
  r[REG_RIP] = (greg_t)(uintptr_t)cy_longjmp;
#elif defined(__linux__) && defined(__aarch64__)
  ucontext_t* c = context;
  c->uc_mcontext.regs[0] = (uintptr_t)&chunk->jb;
  c->uc_mcontext.regs[1] = (u64)why;
  c->uc_mcontext.pc = (uintptr_t)cy_longjmp;
#else
  (void)context; (void)chunk; (void)why;
  return false;
#endif
  return true;
}
/* Is this address in the program itself, and not in a library or in the system, where a thread may hold locks? */
static bool in_program(uintptr_t pc) {
#if defined(_WIN32)
  extern const char __ImageBase[];
  const IMAGE_NT_HEADERS* nt = (const IMAGE_NT_HEADERS*)(const void*)(__ImageBase + ((const IMAGE_DOS_HEADER*)(const void*)__ImageBase)->e_lfanew);
  return pc - (uintptr_t)__ImageBase < nt->OptionalHeader.SizeOfImage;
#elif defined(__linux__)
  extern const char __executable_start[], _end[];
  return pc - (uintptr_t)__executable_start < (uintptr_t)_end - (uintptr_t)__executable_start;
#else
  (void)pc;
  return false;
#endif
}
/* Tries to send another thread back, whose chunk is *chunk. When it is at a bad place, nothing happens: try again a little later. */
#ifdef _WIN32
void cy_tear(u64 thread, CyHandler* const* chunk) {
  HANDLE t = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_SET_CONTEXT, FALSE, (DWORD)thread);
  if (!t) return;
  if (SuspendThread(t) != (DWORD)-1) {
    CONTEXT c = { .ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER };
    if (GetThreadContext(t, &c)) { /* waits until the thread has stopped */
      const CyHandler* h = __atomic_load_n(chunk, __ATOMIC_ACQUIRE);
      if (h && in_program(c.Rip) && send_back(&c, h, 2)) SetThreadContext(t, &c);
    }
    ResumeThread(t);
  }
  CloseHandle(t);
}
u64 cy_thread_id(void) { return GetCurrentThreadId(); }
#else
static void on_tear(int sig, siginfo_t* info, void* context) {
  (void)sig; (void)info;
#if defined(__linux__) && defined(__x86_64__)
  const uintptr_t pc = (uintptr_t)((ucontext_t*)context)->uc_mcontext.gregs[REG_RIP];
#elif defined(__linux__) && defined(__aarch64__)
  const uintptr_t pc = ((ucontext_t*)context)->uc_mcontext.pc;
#else
  const uintptr_t pc = 0;
#endif
  if (cy_th.chunk && __atomic_load_n(cy_loop_stop, __ATOMIC_ACQUIRE) && in_program(pc)) send_back(context, cy_th.chunk, 2); /* the signal may come late */
}
void cy_tear(u64 thread, CyHandler* const* chunk) {
  static bool ready; /* only the thread that holds the pool comes here */
  if (!ready) {
    const struct sigaction a = { .sa_sigaction = on_tear, .sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART };
    ready = !sigaction(SIGURG, &a, NULL); /* a signal that means nothing to a program that does not ask for it */
  }
  if (ready && __atomic_load_n(chunk, __ATOMIC_ACQUIRE)) pthread_kill((pthread_t)thread, SIGURG);
}
u64 cy_thread_id(void) { return (u64)pthread_self(); }
#endif
/* The thread was torn out of its work, maybe out of a collection: whatever its heap looks like, it gets a new one. */
void cy_heap_renew(void) {
  CyHeap* h = cy_th.heap;
  CyHandler* handlers = cy_th.handlers;
#ifndef _WIN32
  sigaltstack(&(stack_t){ .ss_flags = SS_DISABLE }, NULL);
  free(h->sigstack);
#endif
  os_release(h->reservation, h->reserved);
  cy_th.deep = NULL; /* it may be half changed, so it is not even freed */
  thread_start(cy_th.stack_base, false);
  cy_th.handlers = handlers;
}
#endif

#ifdef _WIN32
static UINT old_output_cp;
static DWORD crash_helper;
static LONG crashed; /* id of the thread whose fault is being reported */

static DWORD WINAPI flush_thread(void* arg) {
  if (arg) cy_io_shutdown(); else cy_out_flush();
  return 0;
}
static DWORD WINAPI overflow_thread(void* arg) {
  Text t = { 0 };
  Frames f = { .sorted = sort_funcs() };
  if (f.sorted) {
    CONTEXT c = *((EXCEPTION_POINTERS*)arg)->ContextRecord;
    walk_stack(&f, &c);
    put_frames(&t, &f, NULL);
  }
  put(&t, overflow_text, sizeof overflow_text - 1);
  write_stderr(t.p, t.len);
  return 0;
}
/* Reports run on a fresh thread: this one may have no stack left, or hold a lock that the flush needs. */
static bool run_aside(LPTHREAD_START_ROUTINE fn, void* arg, DWORD ms) {
  HANDLE h = CreateThread(NULL, 1 << 20, fn, arg, STACK_SIZE_PARAM_IS_A_RESERVATION, &crash_helper);
  if (h) WaitForSingleObject(h, ms);
  return h != NULL;
}
/* Windows reports a stack overflow, too, when there is no memory left for the next page of a stack. */
static bool stack_starved(const EXCEPTION_POINTERS* x) {
  MEMORY_BASIC_INFORMATION m;
  if (x->ExceptionRecord->NumberParameters < 2 || !VirtualQuery((void*)x->ContextRecord->Rsp, &m, sizeof m)) return false;
  return x->ExceptionRecord->ExceptionInformation[1] - (uintptr_t)m.AllocationBase > (256 << 10);
}
static CY_COLD LONG crash(EXCEPTION_POINTERS* x) {
  LONG me = (LONG)GetCurrentThreadId(), first = InterlockedCompareExchange(&crashed, me, 0);
  if (first == me) TerminateProcess(GetCurrentProcess(), 3); /* the report failed */
  if (first) {
    if (me == (LONG)crash_helper) ExitThread(1);
    Sleep(INFINITE);
  }
  DWORD code = x->ExceptionRecord->ExceptionCode;
  bool overflow = code == EXCEPTION_STACK_OVERFLOW;
  if (!run_aside(flush_thread, overflow ? x : NULL, 2000)) flush_thread(overflow ? x : NULL); /* no memory for a thread */
  if (overflow && stack_starved(x)) {
    static const char msg[] = "MemoryError: out of memory (the stack cannot grow)\n";
    write_stderr(msg, sizeof msg - 1);
  } else if (overflow) {
    if (!run_aside(overflow_thread, x, 20000)) write_stderr(overflow_text, sizeof overflow_text - 1);
  } else {
    char msg[80];
    int n = code == EXCEPTION_ACCESS_VIOLATION ? snprintf(msg, sizeof msg, "fatal: internal error (access violation)\n")
                                               : snprintf(msg, sizeof msg, "fatal: internal error (0x%08lX)\n", code);
    write_stderr(msg, (size_t)n);
  }
  if (old_output_cp) SetConsoleOutputCP(old_output_cp);
  TerminateProcess(GetCurrentProcess(), overflow ? 1 : 3);
  return EXCEPTION_CONTINUE_SEARCH;
}
static LONG CALLBACK on_exception(EXCEPTION_POINTERS* x) {
#ifdef CY_MT
  if (x->ExceptionRecord->ExceptionCode == EXCEPTION_STACK_OVERFLOW && cy_th.chunk && send_back(x->ContextRecord, cy_th.chunk, 3)) return EXCEPTION_CONTINUE_EXECUTION;
#endif
  return x->ExceptionRecord->ExceptionCode == EXCEPTION_STACK_OVERFLOW ? crash(x) : EXCEPTION_CONTINUE_SEARCH;
}
static void install_crash_handlers(void) {
  AddVectoredExceptionHandler(1, on_exception);
  SetUnhandledExceptionFilter(crash); /* last chance only: foreign code may handle its own faults */
}
#else
static void on_segv(int sig, siginfo_t* info, void* context) {
  const ucontext_t* c = context;
#if defined(__x86_64__)
  uintptr_t sp = (uintptr_t)c->uc_mcontext.gregs[REG_RSP];
#else
  uintptr_t sp = c->uc_mcontext.sp;
#endif
  uintptr_t addr = (uintptr_t)info->si_addr;
  (void)sig;
#ifdef CY_MT
  if (cy_th.chunk && addr < sp + 4096 && addr + (1 << 20) > sp && send_back(context, cy_th.chunk, 3)) return;
#endif
  /* The first thread reports its fault and ends the program; others that fail meanwhile wait for that. A second fault of this one kills the process, because
     both signals are blocked while it is here. */
  static void* reporting;
  if (__atomic_exchange_n(&reporting, (void*)&cy_th, __ATOMIC_ACQ_REL)) for (;;) pause();
  signal(SIGALRM, SIG_DFL); /* a deadlock in the code below ends it, too */
  alarm(10);
  cy_out_rescue(); /* what the program has printed comes before the report of its end, as on every other way out */
  if (addr < sp + 4096 && addr + (1 << 20) > sp) {
    Text t = { 0 };
    Frames f = { .sorted = sort_funcs() };
    if (f.sorted) {
      walk_here(&f);
      put_frames(&t, &f, NULL);
    }
    put(&t, overflow_text, sizeof overflow_text - 1);
    write_stderr(t.p, t.len);
    cy_io_shutdown();
    _exit(1);
  }
  static const char msg[] = "fatal: internal error (access violation)\n";
  write_stderr(msg, sizeof msg - 1);
  cy_out_flush();
  _exit(3);
}
static void install_crash_handlers(void) {
  struct sigaction a = { .sa_sigaction = on_segv, .sa_flags = SA_SIGINFO | SA_ONSTACK };
  sigaddset(&a.sa_mask, SIGSEGV);
  sigaddset(&a.sa_mask, SIGBUS);
  sigaction(SIGSEGV, &a, NULL);
  sigaction(SIGBUS, &a, NULL);
}
#endif

/* ------------------------------------------------------------------ program entry */

void (*cy_exit_hook)(void);

/* For the modules traceback and sys: the exception that this thread raised last. In an except block it is the one being handled. */
CyR cys_raised_type(void) { const CyExc* e = cy_th.extra; return cy_r(cy_str_z(e ? cy_types[e->h.tid].name : "")); }
CyR cys_raised_text(void) { const CyExc* e = cy_th.extra; return cy_r(e && cy_s_has(e->message) ? e->message : CY_S_EMPTY); }
const void* cys_raised_loc(void) { const CyExc* e = cy_th.extra; return e ? e->loc : NULL; }
CyR cys_loc_text(const void* p) {
  const CyLoc* l = p;
  char t[1200];
  if (!l) return cy_r(CY_S_EMPTY);
  const bool top = !l->func || l->func[0] == '<';
  snprintf(t, sizeof t, "File \"%.1000s\", line %d, in %.150s", l->file, (int)l->line, top ? "<module>" : l->func);
  return cy_r(cy_str_z(t));
}

/* For the modules threading and atexit, which keep the functions reachable: as in Python the threads are finished first, then come the functions of atexit. */
static CyClosure* at_exit[2];
static void run_at_exit(void) {
  for (int i = 0; i < 2; i++) {
    const CyClosure* f = at_exit[i];
    at_exit[i] = NULL;
    if (!f) continue;
    cy_out_flush();
    ((void (*)(void*))f->code)(f->env);
  }
}
void cys_at_exit(void* f) { at_exit[1] = f; }
void cys_finish_threads(void* f) { at_exit[0] = f; }

#ifdef CY_MT
static void os_sleep_long(void) {
#ifdef _WIN32
  Sleep(1000);
#else
  sleep(1);
#endif
}
#endif
void cy_exit(i64 code) {
#ifdef CY_MT
  /* A program ends once, and the first thread that wants it decides how: exit() of the C library must not run in two threads. The same thread may come here
     again, out of a function that runs at the end. */
  static u32 ending;
  static const CyHeap* by;
  if (__atomic_exchange_n(&ending, 1, __ATOMIC_ACQ_REL) && __atomic_load_n(&by, __ATOMIC_RELAXED) != cy_th.heap) for (;;) os_sleep_long();
  __atomic_store_n(&by, cy_th.heap, __ATOMIC_RELAXED);
#endif
  /* The functions belong to the main thread, like all objects that they know. When another thread ends the program, that one may be in the middle of
     changing them: they are left out. */
  if (cy_th.heap == main_heap) {
    run_at_exit();
    /* (one of them may have used Python for the first time) */
    void (*hook)(void) = cy_exit_hook;
    cy_exit_hook = NULL;
    if (hook) {
      cy_out_flush();
      hook();
    }
  }
  cy_signals_end(true);
  cy_io_shutdown();
#ifdef _WIN32
  if (old_output_cp) SetConsoleOutputCP(old_output_cp);
#endif
  if (code == CY_INTERRUPTED) cy_die_interrupted();
  exit((int)code);
}

#ifdef _WIN32
/* Splits the command line with the rules of the Microsoft C runtime and converts it to UTF-8. */
static void init_args(void) {
  const WCHAR* s = GetCommandLineW();
  size_t n = wcslen(s);
  WCHAR* w = malloc((n + 1) * sizeof *w);         /* one argument */
  char* out = malloc(3 * n + n / 2 + 2);          /* all of them */
  cy_argv = malloc((n / 2 + 2) * sizeof *cy_argv);
  if (!w || !out || !cy_argv) fatal("out of memory");
  while (*s || !cy_argc) {
    size_t k = 0;
    bool quoted = false;
    if (!cy_argc) { /* the program name knows no escapes */
      for (; *s && (quoted || (*s != ' ' && *s != '\t')); s++) if (*s == '"') quoted = !quoted; else w[k++] = *s;
    } else {
      while (*s && (quoted || (*s != ' ' && *s != '\t'))) {
        size_t slashes = 0;
        while (*s == '\\') { slashes++; s++; }
        if (*s == '"') { /* backslashes are special only in front of a quote */
          for (size_t i = 0; i < slashes / 2; i++) w[k++] = '\\';
          if (slashes % 2) w[k++] = '"';
          else if (quoted && s[1] == '"') { w[k++] = '"'; s++; }
          else quoted = !quoted;
          s++;
        } else if (slashes) while (slashes--) w[k++] = '\\';
        else w[k++] = *s++;
      }
    }
    cy_argv[cy_argc++] = out;
    int len = WideCharToMultiByte(CP_UTF8, 0, w, (int)k, out, (int)(3 * k), NULL, NULL);
    out[len] = 0;
    out += len + 1;
    while (*s == ' ' || *s == '\t') s++;
  }
  cy_argv[cy_argc] = NULL;
  free(w);
}
#endif

#include "cpu.h"

int main(int argc, char** argv) {
  cpu_look();
#ifdef _WIN32
  init_args();
  void* stack_base = NULL; /* thread_start() knows better */
  if (GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) == FILE_TYPE_CHAR ||
      GetFileType(GetStdHandle(STD_ERROR_HANDLE)) == FILE_TYPE_CHAR) {
    old_output_cp = GetConsoleOutputCP();
    SetConsoleOutputCP(CP_UTF8);
  }
#else
  cy_argc = argc;
  cy_argv = argv;
  void* stack_base = argv; /* above every frame of the program */
  struct rlimit r;
  const rlim_t want = 112 << 20; /* the kernel leaves at least 128 MB below the main stack */
  if (!getrlimit(RLIMIT_STACK, &r) && r.rlim_cur != RLIM_INFINITY && r.rlim_cur < want) {
    r.rlim_cur = r.rlim_max == RLIM_INFINITY ? want : MIN(want, r.rlim_max);
    setrlimit(RLIMIT_STACK, &r);
  }
#endif
  take_calls_file();
  install_crash_handlers();
  thread_start(stack_base, true);
  cy_signals_init();
  cy_io_init();
  cy_user_main();
  cy_exit(0);
}
