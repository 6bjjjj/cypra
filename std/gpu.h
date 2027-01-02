/* The graphics card as a calculator: memory that both sides see, programs, waiting, and errors that the card reports. The compiler writes the calls
   for loops in @gpu functions (compiler/src/cgen/card.rs), gpu.cyp those for arrays. OpenGL itself is reached through glcore.h.

   A call of an @gpu function does not wait for the card. Every start of a program gets a number; memory remembers the last start that used it and
   the last one that wrote it. Whoever needs the memory on the processor waits until that number is done. */
#ifndef CY_GPU_H
#define CY_GPU_H
#include <stddef.h>
#include "cypra.h"
#include "glcore.h"
#ifndef _WIN32
#include <pthread.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#endif

#define CYG_FN static __attribute__((unused))
#define CYG_COLD static CY_COLD __attribute__((unused))
enum { CYG_HEAD = 11 };  /* words in front of the numbers of a program, see gpu/glsl.rs */
enum { CYG_LONG = 1, CYG_DOUBLE = 2, CYG_LONG_ATOMIC = 4 };
/* What has to wait for a loop: storage, mapped memory, updates; and for drawing vertices, indices, commands, uniforms, pixels: they cost time and are left out until
   a program asks for the number of an array */
enum { CYG_LOOPS = 0x2000 | 0x4000 | 0x200, CYG_DRAWS = 0x1 | 0x2 | 0x40 | 0x4 | 0x80 };
enum { CYG_READ = 1, CYG_WRITE = 2, CYG_COVER = 4, CYG_VIEW = 8 };

/* A place where a shader found a mistake */
typedef struct { i32 kind; const CyLoc* loc; const char* text; u32 tid, size; } CygSite;
enum { CYG_INDEX = 100, CYG_RAISE };
/* Several rounds of a loop in one start of an NVIDIA card, for programs that call it again and again with its two arrays exchanged. The texts come from
   gpu/steps.rs, gpucuda.h decides when they run */
typedef struct {
  const char* ptx;
  u8 rounds;
  i32 cols, rows, threads, edge;   /* a thread writes cols x rows cells; the array has at least `edge` rows */
  i32 gl;                          /* 0 not translated yet, -1 impossible */
} CygStepsText;
typedef struct {
  u8 from, to;                     /* which array is read, which one is written */
  u8 top;                          /* the texts are right for cells up to this number, and give such cells */
  bool makes;                      /* the ordinary loop gives such cells whatever it reads */
  u8 texts;
  CygStepsText text[2];            /* the one with the most rounds first */
  f64 cells;                       /* calculated so far, one round at a time */
  i32 burst, expect;               /* rounds since something else came, and how many there were the last time: cycu_alone in gpuown.h */
  u64 needs;
} CygSteps;
/* One loop */
typedef struct {
  const char* name;
  const CyLoc* loc;
  const char* text[2];          /* for numbers that passed the tests of the compiler, and for all others */
  u8 ways;                      /* of the texts for NVIDIA's cards: 1, 2 (careful) every iteration has a block of threads for itself, 4 blocks collect what they add to lists */
  const char* ptx[4];           /* the same for NVIDIA's cards without OpenGL, see gpucuda.h; 2 and 3 for short rows, when they differ */
  const CygSite* sites[6];      /* of both texts, then of both texts for NVIDIA's cards, then of the two in block */
  const char* block[2];         /* or NULL: both once more for OpenGL, with a block of threads for every iteration; the memory that it shares, what it needs */
  u32 room[2];
  u8 asks[2];
  u8 needs[2];
  u8 gathers;                   /* the texts for OpenGL can collect in the memory of a block what they add to lists */
  u8 bufs, views, axes, sums;
  u8 flat;                      /* the iterations are counted through; otherwise a group is a square of 8 x 8 or a cube of 4 x 4 x 4 */
  u8 heavy;                     /* it has loops of its own */
  u8 watch;                     /* ... of which nobody knows how long they take */
  u16 words;
  u32 effort;                   /* operations of an iteration, about */
  const u8* flags;              /* of every list */
  u32* peak;                    /* the largest numbers from outside for which the cost is known */
  CygSteps* steps;              /* or NULL */
  struct CygOwn* own;           /* or NULL: many starts over own elements in one, see gpuown.h */
  /* filled in when the program runs */
  u32 id;
  u32 gl[4];                    /* number: 1 for the careful text, + 2 for short rows */
  i8 state[4];                  /* 0 not translated yet, 1 ready, -1 impossible */
  bool shares[2];               /* the text in block was taken */
  f64 cost;                     /* seconds for an iteration, the worst that was seen */
  u64 calls, items, careful, here;
  const char* why;              /* it runs on the processor */
  f64 seconds;
} CygProgram;

/* ------------------------------------------------------------------ state */

/* The cell of an array. Three kinds: ordinary memory (o.name is 0); a buffer that both sides see (cards that work in the memory of the processor);
   ordinary memory with a twin on the card, for cards with memory of their own. For these the numbers of the starts carry the mark CYG_TWIN when a copy
   is due. `used` and `wrote` stay until the processor looks at the elements or changes them: so they also tell on which side the newest numbers are, which
   does not depend on how quick the card is. */
#define CYG_TWIN ((u64)1 << 63)
typedef struct CygMem {
  CyGlOwned o;
  CyListU8 list;               /* its elements as a list: the address of this keeps the cell alive */
  i64 bytes;
  void* old;                   /* its memory before it moved to the card: somebody may still read there */
  i64 pages, old_pages;        /* so many bytes of its memory, and of the old one, come from cyg_pages; 0: from malloc */
  u64 used, wrote;             /* the last start that used and that wrote it; 0: the processor has been there since */
  bool twin, stale;            /* stale: the twin does not know the newest numbers */
  bool blank, raw;             /* blank: nobody has written since it was made, all of it is 0; raw: the first loop writes all of it. Then nothing has to be sent to the card */
  bool shown;                  /* something is drawn with it */
  struct CygMem *next, **link; /* the cells that a start has used, see cyg.busy */
} CygMem;
typedef struct { u32 name; u8* map; i64 size; u64 used; u32 twin; } CygPart; /* memory for lists: one that both sides see, or a twin on the card, or both */

/* Buffers of arrays that are gone, for new ones: making one takes the driver longer than filling it */
typedef struct { u32 name, group; u8* map; i64 size; u64 used; } CygSpare;
enum { CYG_POOL = 24, CYG_FENCES = 64, CYG_LINES = 2048, CYG_SPARES = 64, CYG_SPARE_BYTES = 256 << 20 };
CY_ONE struct {
  i32 state;                   /* 0 not asked yet, 1 there, -1 not there */
  bool off;                    /* gpu.use(False) */
  bool must;                   /* CYPRA_GPU=1: no silent way out */
  bool always;                 /* also loops for which the processor is faster */
  bool weak;                   /* ... which are all of them */
  bool own;                    /* the card has memory of its own, and reads that of the processor through a slow bus */
  bool profile;
  bool slow;                   /* for tests: always the careful programs */
  u32 thread;
  u8 has;                      /* CYG_LONG... */
  char why[512];
  u64 issued, done;            /* starts */
  struct { void* sync; u64 upto; } fence[CYG_FENCES];
  i32 fences;                  /* the oldest first */
  CygPart pool[CYG_POOL];
  i32 parts;
  CygPart sums, dummy;
  CygSpare spare[CYG_SPARES];  /* the oldest first */
  i32 spares;
  i64 spare_bytes;
  i64 made, collections;       /* bytes of new buffers since the last collection, and how many there were then */
  struct CygMem* busy;         /* cells whose used or wrote is not 0 */
  volatile u32* err;           /* seen by all programs: 0-2 an error, 3 a start that was told to end; from 16 on CYG_LINES times 16 words: starts up to
                                  this number must end */
  u32 starts;
  bool watched;
  volatile u32 watch;          /* the last start that may take too long, 0 when it is done */
  volatile i64 since;          /* when the first of them was given to the card */
  u64 watch_issue;
  i64 sent;                    /* when the work was handed over to the card the last time, in ns */
  f64 watch_cost;
  u32 err_name;
  CygProgram* programs[4096];
  u32 nprograms;
  u32 timer[2];
  bool lost;
  bool shown;                  /* something is drawn with an array, or could be */
} cyg;

/* One thread works with the card; others may read arrays at the same time. What both look at (state, off, lost, issued, done, busy; `used` and `wrote` of a cell) is written with the
   first of these, and read with the second by all that may run on another thread. */
#define CYG_TELL(place, v) __atomic_store_n(&(place), (v), __ATOMIC_RELEASE)
#define CYG_SEEN(place) __atomic_load_n(&(place), __ATOMIC_ACQUIRE)

CYG_COLD CY_NORET void cyg_fail(const char* what) { cy_raise(CY_E_RUNTIME, NULL, "%s: %s", what, cygl_text); }

static void cyg_drop(u32* b) { if (*b) { cygl_forget_buffer(*b); gl.DeleteBuffers(1, b); } *b = 0; }
/* Shaders see buffers as words of 4 or 8 bytes. A last word that is not complete does not exist for them (AMD's driver is generous, others drop what is written there), so
   buffers and the ranges that are bound are always rounded up. */
#define CYG_WHOLE(bytes) (((bytes) + 7) & ~(i64)7)
CYG_FN u32 cyg_buffer(i64 bytes, u8** map) { /* mapped for as long as it lives; the processor's caches work on it */
  u32 b = 0;
  const u32 flags = 0x02 | 0x01 | 0x40 | 0x80; /* write, read, persistent, coherent */
  bytes = CYG_WHOLE(bytes);
  gl.CreateBuffers(1, &b);
  gl.NamedBufferStorage(b, bytes, NULL, flags | 0x0100 | 0x0200); /* + dynamic, client storage */
  *map = gl.MapNamedBufferRange(b, 0, bytes, flags);
  if (*map && !gl.GetError()) return b;
  while (gl.GetError()) {}
  cyg_drop(&b);
  *map = NULL;
  return 0;
}

/* A buffer that only the card sees, with these numbers in it at first (then bytes is a multiple of 8) */
static u32 cyg_plain(i64 bytes, const void* data) {
  u32 b = 0;
  bytes = CYG_WHOLE(bytes);
  gl.CreateBuffers(1, &b);
  gl.NamedBufferStorage(b, bytes, data, 0x0100);
  if (!gl.GetError()) return b;
  while (gl.GetError()) {}
  cyg_drop(&b);
  return 0;
}
static i64 cygc_now(void) { /* nanoseconds */
#ifdef _WIN32
  LARGE_INTEGER f, t;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&t);
  return (i64)((__int128)t.QuadPart * 1000000000 / f.QuadPart);
#else
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (i64)t.tv_sec * 1000000000 + t.tv_nsec;
#endif
}
/* Waits for a mark in the stream of commands; the answers are those of glClientWaitSync. poll: asks again and again for a while before the thread sleeps */
static u32 cygc_wait_for(void* sync, bool poll) {
  u32 r = gl.ClientWaitSync(sync, 1, 0); /* 1: the commands before it go to the card first */
  if (r != 0x911B) return r;
  if (poll) for (const i64 end = cygc_now() + 2000000; r == 0x911B && cygc_now() < end; ) {
#if defined(__x86_64__) || defined(__i386__)
    for (i32 i = 0; i < 16; i++) __builtin_ia32_pause();
#endif
    r = gl.ClientWaitSync(sync, 0, 0);
  }
  return r == 0x911B ? gl.ClientWaitSync(sync, 0, 100000000) : r;
}
#include "gpucard.h"
#include "gpucuda.h"

/* The program ends: nobody may touch the memory of the card from now on (the watching thread), and what is still running there is waited for */
static void cyg_end(void) {
  if (cyg.watch) for (i32 i = 0; i < CYG_LINES; i++) cyg.err[16 + i * 16] = cyg.starts; /* a loop without an end has to stop now */
  cyg.watch = 0;
  if (cyg.state == 1 && !cyg.lost && cyg.thread == cygl_thread() && cygl_here() >= 0) gl.Finish();
  CYG_TELL(cyg.state, -1);
}
static CY_COLD bool cyg_start_up(void) { /* one thread does it; the others work on the processor until the card is there, and afterwards, too */
  if (CYG_DRAWS_TOO && !cy_on_main()) return false; /* (OpenGL belongs to the thread that draws) */
  i32 asked = 0;
  if (!__atomic_compare_exchange_n(&cyg.state, &asked, -1, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) return asked == 1;
  const char* e = cy_getenv("CYPRA_GPU");
  cyg.thread = cygl_thread();
  cyg.must = cyg.always = e && *e == '1';
  cyg.profile = cy_getenv("CYPRA_GPU_PROFILE") != NULL;
  cyg.slow = cy_getenv("CYPRA_GPU_CAREFUL") != NULL;
  if (e && *e == '0') { snprintf(cyg.why, sizeof cyg.why, "it is switched off by CYPRA_GPU=0"); return false; }
  if (cycu_start()) {
    cyg.has = CYG_LONG | CYG_LONG_ATOMIC | CYG_DOUBLE;
    if (cygc_limit("nomap")) cygc.map = false;
  } else {
    if (!cygl_ready()) {
      snprintf(cyg.why, sizeof cyg.why, "%s", cygl_text);
      if (cyg.must) cyg_fail("the graphics card cannot be used");
      return false;
    }
    if (!cygl_offers(430, "ARB_compute_shader") || !cygl_offers(430, "ARB_shader_storage_buffer_object") || !cygl_offers(430, "ARB_explicit_uniform_location")) {
      const char* v = gl.GetString(0x1F02);
      snprintf(cyg.why, sizeof cyg.why, "loops need OpenGL 4.3, this driver offers %s", v ? v : "less");
      if (cyg.must) { cygl_say("%s", cyg.why); cyg_fail("the graphics card cannot be used"); }
      return false;
    }
    cygc_limits();
    if (cygl_extension("ARB_gpu_shader_int64") && !cygc_limit("nolong")) {
      cyg.has |= CYG_LONG;
      if (cygl_extension("NV_shader_atomic_int64") || cygl_extension("EXT_shader_atomic_int64")) cyg.has |= CYG_LONG_ATOMIC;
    }
    if (cygl_offers(400, "ARB_gpu_shader_fp64") && !cygc_limit("nodouble")) cyg.has |= CYG_DOUBLE;
  }
  const i64 room = 64 + CYG_LINES * 64;
  u8* map = NULL;
  if (cygc.map && !(cyg.err_name = cyg_buffer(room, &map))) cygc.map = false; /* the driver says yes and means no */
  if (!cygc.map) {
    map = malloc((size_t)room);
    if (!map) { snprintf(cyg.why, sizeof cyg.why, "out of memory"); return false; }
    memset(map, 0, (size_t)room);
    cyg.err_name = cyg_plain(room, map);
  } else memset(map, 0, (size_t)room);
  cyg.err = (volatile u32*)(void*)map;
  map = calloc(65536, 1);
  cyg.dummy.size = 65536;
  cyg.dummy.name = map ? cyg_plain(65536, map) : 0;
  free(map);
  gl.CreateQueries(0x8E28, 2, cyg.timer);
  while (gl.GetError()) {}
  if (!cycu.on) cygc_learn();
  /* OpenGL does not tell where the memory is. A processor's own graphics read both kinds equally fast, others need the slow bus for one of them */
  cyg.own = !cygc.map || (cygc.reads_host > 0 && cygc.reads_own > 2 * cygc.reads_host);
  if (cygc.map) {
    if (cygc_limit("own")) cyg.own = true;
    if (cygc_limit("shared")) cyg.own = false;
  }
  cyg.weak = cygc.measured && cygc.rate < cygc.host;
  if (cygc_limit("weak")) cyg.weak = true;
  if (cygc_limit("strong")) cyg.weak = false;
  if (cyg.weak && !cyg.always) {
    const char* card = gl.GetString(0x1F01);
    snprintf(cyg.why, sizeof cyg.why, "the processor is faster: %.0f against %.0f billion operations per second of %s", cygc.host * 1e-9, cygc.rate * 1e-9, card ? card : "the card");
  }
  CYG_TELL(cyg.state, 1);
  atexit(cyg_end); /* after that of the context, so it runs before it */
  return true;
}
/* May this thread give work to the card now? */
CY_INLINE bool cyg_on(void) {
  const i32 state = CYG_SEEN(cyg.state);
  if (CY_UNLIKELY(state < 0 || CYG_SEEN(cyg.off))) return false;
  if (CY_UNLIKELY(!state) && !cyg_start_up()) return false;
  return cyg.thread == cygl_thread() && !CYG_SEEN(cyg.lost);
}
/* The context may have changed since the last call: a window was opened */
CY_INLINE CyGlContext* cyg_context(void) {
  if (CY_UNLIKELY(!cygl_ready())) cyg_fail("the graphics card cannot be used any more");
  return cygl_last;
}

/* ------------------------------------------------------------------ errors of the card */

static __attribute__((noinline, unused)) void cyg_wait(u64 upto);
static CY_COLD CY_NORET void cyg_raise_error(void) {
  cyg_wait(cyg.issued); /* the index and the length are written after the number */
  if (cyg.err[0] >> 31) cycu_own_error(cyg.err);
  const u32 code = cyg.err[0], a = cyg.err[1], b = cyg.err[2];
  cyg.err[0] = 0;
  const CygProgram* p = cyg.programs[code >> 13];
  const CygSite* s = &p->sites[(code >> 12 & 1) + (cycu.on ? 2 : p->shares[code >> 12 & 1] ? 4 : 0)][(code & 4095) - 1];
  if (s->kind == CYG_INDEX) cy_raise_more(CY_E_INDEX, s->loc, s->text, "index %lld, length %lld", (long long)(i32)a, (long long)b);
  if (s->kind == CYG_RAISE) {
    CyExc* x = cy_alloc(s->size, s->tid);
    if (*s->text == 1) x->detail = cy_str_z(s->text + 1); else x->message = cy_str_z(s->text); /* 1: an assert without a text */
    cy_throw(x, s->loc);
  }
  cy_raise((CyExcKind)s->kind, s->loc, "%s", s->text);
}
/* Without memory that both sides see all the time the reports have to be fetched, see cyg_wait() */
static CY_COLD void cyg_fetch_errors(void) {
  u32 v[4] = { 0 };
  gl.GetNamedBufferSubData(cyg.err_name, 0, 16, v);
  for (i32 i = 0; i < 4; i++) cyg.err[i] = v[i];
  if (v[0]) { v[0] = 0; gl.NamedBufferSubData(cyg.err_name, 0, 4, v); }
}
/* Something that an earlier start has reported? */
CY_INLINE void cyg_errors(void) { if (CY_UNLIKELY(cyg.err && cyg.err[0])) cyg_raise_error(); }

/* ------------------------------------------------------------------ waiting */

/* From now on everything runs on the processor. What the card had not finished is gone; the program gets one error for that and can go on. */
static CY_COLD void cyg_lose(void) {
  CYG_TELL(cyg.lost, true);
  cyg.watch = 0;
  snprintf(cyg.why, sizeof cyg.why, "it has stopped working while the program ran: the system has reset it, or it was taken away");
}

CYG_FN void cyg_mark(void) { /* a point that can be waited for */
  if (cyg.fences && cyg.fence[cyg.fences - 1].upto == cyg.issued) return;
  if (cyg.fences == CYG_FENCES) {
    gl.DeleteSync(cyg.fence[0].sync);
    memmove(cyg.fence, cyg.fence + 1, (CYG_FENCES - 1) * sizeof *cyg.fence);
    cyg.fences--;
  }
  cyg.fence[cyg.fences].sync = gl.FenceSync(0x9117, 0);
  cyg.fence[cyg.fences++].upto = cyg.issued;
}
static __attribute__((noinline, unused)) void cyg_wait(u64 upto) {
  if (upto <= CYG_SEEN(cyg.done)) return;
  if (CY_UNLIKELY(CYG_SEEN(cyg.lost))) return; /* nothing will come any more; the program has heard of it */
  if (cyg.thread != cygl_thread()) cy_raise(CY_E_RUNTIME, NULL, "the graphics card is still working on this array, and only the thread that started the loop can wait for it: call gpu.sync() there first");
  cyg_context();
  if (!cyg.fences || cyg.fence[cyg.fences - 1].upto < upto) cyg_mark();
  i32 k = 0;
  while (cyg.fence[k].upto < upto) k++;
  u32 r = cygc_wait_for(cyg.fence[k].sync, cygc.poll);
  for (i32 i = 0; r == 0x911B; i++) {
    r = gl.ClientWaitSync(cyg.fence[k].sync, 1, 100000000);
    if (r == 0x911B && i > 100) { cygl_say("it does not answer"); cyg_lose(); cyg_fail("the graphics card has stopped"); }
  }
  if (CY_UNLIKELY(r == 0x911D) || CY_UNLIKELY(cygl_was_reset()) || CY_UNLIKELY(cygc.lose && cyg.issued >= cygc.lose)) {
    cyg_lose();
    cygl_say("the system has reset it, because a loop took longer than two seconds or because of an error in the driver");
    cyg_fail("the graphics card has stopped");
  }
  CYG_TELL(cyg.done, cyg.fence[k].upto);
  if (cyg.done >= cyg.watch_issue) { cyg.watch = 0; cyg.watch_cost = 0; }
  for (i32 i = 0; i <= k; i++) gl.DeleteSync(cyg.fence[i].sync);
  cyg.fences -= k + 1;
  memmove(cyg.fence, cyg.fence + k + 1, (size_t)cyg.fences * sizeof *cyg.fence);
  if (CY_UNLIKELY(!cygc.map)) cyg_fetch_errors();
}
static void cyg_home(void);
/* All work is done and every error has been raised */
CYG_FN void cyg_sync(void) {
  if (CYG_SEEN(cyg.state) != 1 || CYG_SEEN(cyg.lost) || cyg.thread != cygl_thread()) return;
  if (cycu.on) cyg_wait(cyg.issued); /* what other threads want to read, they fetch themselves */
  else cyg_home();
  cyg_errors();
}

/* ------------------------------------------------------------------ arrays */

static void cyg_link(CygMem* m) { /* a start uses it */
  if (m->link) return;
  m->next = cyg.busy;
  m->link = &cyg.busy;
  if (m->next) m->next->link = &m->next;
  CYG_TELL(cyg.busy, m);
}
static void cyg_unlink(CygMem* m) {
  if (!m->link) return;
  CYG_TELL(*m->link, m->next);
  if (m->next) m->next->link = m->link;
  m->next = NULL;
  m->link = NULL;
}
/* Sizes of buffers: a multiple of 4096, and in every doubling only eight different ones, so that the memory of one array often fits for the next */
static i64 cyg_round(i64 bytes) {
  i64 step = 4096;
  while (step * 16 <= bytes) step *= 2;
  return (bytes + step - 1) / step * step;
}
static void cyg_take_spare(i32 i) { /* removes it from the list */
  cyg.spare_bytes -= cyg.spare[i].size;
  memmove(cyg.spare + i, cyg.spare + i + 1, (size_t)(--cyg.spares - i) * sizeof *cyg.spare);
}
/* Zeros for the side of the processor when the card has memory of its own. calloc() writes them into memory that was used before, 4 MB in a sixth of a millisecond: longer
   than most loops need on the card, and hardly anybody looks at them there. A page of the system is made when it is touched for the first time. (Where both work in the
   same memory, and for ordinary loops that fill it, memory that was used before is quicker: new pages cost 1.5 ms for 4 MB.) */
enum { CYG_PAGES = 65536 };
static void* cyg_pages(i64 bytes) {
#ifdef _WIN32
  return VirtualAlloc(NULL, (size_t)bytes, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
#else
  void* p = mmap(NULL, (size_t)bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  return p == MAP_FAILED ? NULL : p;
#endif
}
static void cyg_free_side(void* p, i64 pages) {
  if (!pages) { free(p); return; }
#ifdef _WIN32
  VirtualFree(p, 0, MEM_RELEASE);
#else
  munmap(p, (size_t)pages);
#endif
}
static void cyg_mem_gone(void* cell) { /* called by the collector: no call of the driver here */
  CygMem* m = cell;
  cyg_unlink(m);
  cyg_free_side(m->old, m->old_pages);
  const CyGlContext* x = &cygl_context[m->o.context];
  const i64 size = cyg_round(m->bytes);
  /* (whoever has asked for its number may still have it) */
  if (m->o.name && !m->shown && !cyg.lost && cyg.spares < CYG_SPARES && cyg.spare_bytes + size <= CYG_SPARE_BYTES && x->used && !x->gone && x->serial == m->o.serial) {
    const u64 used = (m->used > m->wrote ? m->used : m->wrote) & ~CYG_TWIN;
    cyg.spare[cyg.spares++] = (CygSpare){ m->o.name, x->group, m->twin ? NULL : m->o.map, size, m->twin ? cyg.issued : used };
    cyg.spare_bytes += size;
  } else if (m->o.name) cygl_owner_gone(cell);
  if (!m->o.name || m->twin) cyg_free_side(m->o.map, m->pages);
}
/* A buffer for so many bytes: one that was used before, or a new one. mapped: both sides see it. The caller has made sure that a context is current */
static u32 cyg_find_buffer(i64 bytes, bool mapped, u8** map) {
  const i64 size = cyg_round(bytes);
  const u32 group = cygl_last->group;
  for (i32 again = 0; again < 2; again++) {
    for (i32 i = cyg.spares - 1; i >= 0; i--) {
      const CygSpare s = cyg.spare[i];
      if (s.size != size || s.group != group || (s.map != NULL) != mapped || s.used > cyg.done) continue;
      cyg_take_spare(i);
      if (map) *map = s.map;
      return s.name;
    }
    /* The system needs a long time for new memory, a millisecond for some megabytes. When a program has made much of it since the last collection, and more than the
       collector has to look through, looking for arrays that nobody needs any more is quicker */
    if (cyg.collections != cy_gc_count()) { cyg.collections = cy_gc_count(); cyg.made = 0; }
    const i64 live = 2 * cy_gc_live_bytes();
    if (again || cyg.made < (live > 16 << 20 ? live : 16 << 20)) break;
    cy_gc_collect();
  }
  cyg.made += size;
  /* the old ones are not needed for this size: do not let them fill the memory */
  while (cyg.spares && (cyg.spares == CYG_SPARES || cyg.spare_bytes > CYG_SPARE_BYTES / 2)) { u32 b = cyg.spare[0].name; const bool mine = cyg.spare[0].group == group; cyg_take_spare(0); if (mine) cyg_drop(&b); }
  return mapped ? cyg_buffer(size, map) : cyg_plain(size, NULL);
}
/* pages: zeros that probably nobody looks at */
static void* cyg_make(i64 n, i64 size, bool zero, bool pages) {
  if (n < 0) cy_raise(CY_E_VALUE, NULL, "negative dimensions are not allowed");
  if (size > 0 && n > (((i64)1 << 31) - 1) / size) cy_raise(CY_E_MEMORY, NULL, "an array on the graphics card can have 2 GB, not %lld elements of %lld bytes", (long long)n, (long long)size);
  const i64 bytes = n * size;
  cy_gc_external((size_t)(bytes > (i64)1 << 26 ? (i64)1 << 26 : bytes));
  CygMem* m = cy_handle(sizeof *m, cyg_mem_gone);
  m->o.kind = CYGL_BUFFER;
  m->bytes = bytes;
  if (bytes > 0 && cyg_on() && !cyg.own) {
    cyg_context();
    m->o.context = (i32)(cygl_last - cygl_context); /* the place, not the number of the context */
    m->o.serial = cygl_last->serial;
    m->o.name = cyg_find_buffer(bytes, true, &m->o.map);
    if (!m->o.name) cy_raise(CY_E_MEMORY, NULL, "the graphics card has no room for %lld bytes", (long long)bytes);
    m->o.size = bytes;
    if (zero) memset(m->o.map, 0, (size_t)bytes);
  } else {
    if (pages && (m->o.map = cyg_pages(bytes))) m->pages = bytes;
    else m->o.map = zero || !bytes ? calloc((size_t)(bytes ? bytes : 1), 1) : malloc((size_t)bytes);
    if (!m->o.map) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  }
  m->list.data = m->o.map;
  CY_SET_LEN(&m->list, n);
  CY_SET_CAP(&m->list, n);
  return m;
}
/* Memory for n elements of `size` bytes; zero: all of them are 0, otherwise the caller fills them now */
CYG_FN void* cyg_new(i64 n, i64 size, bool zero) { return cyg_make(n, size, zero, false); }
/* All of them are 0, and nobody writes without cyg_touch: then the card can make its own zeros */
CYG_FN void* cyg_blank(i64 n, i64 size) {
  const bool twin = cyg_on() && cyg.own;
  CygMem* m = cyg_make(n, size, true, twin && size > 0 && n >= CYG_PAGES / size);
  if (m->bytes > 0 && twin) { m->blank = true; m->used = CYG_TWIN; } /* as if a loop had read it: so ordinary code tells when it writes */
  return m;
}
/* ... and all of them are written by the first loop, so that they need not be 0 before. Only for the library */
CYG_FN void* cyg_fresh(i64 n, i64 size) {
  if (cyg_on() && !cyg.own) return cyg_new(n, size, false);
  CygMem* m = cyg_blank(n, size);
  m->raw = m->blank;
  return m;
}
/* The card is going to use a cell: one that was made without it moves there, and a twin gets the newest numbers. all: they will all be replaced */
static __attribute__((noinline, unused)) void cyg_move_in(CygMem* m, bool all) {
  if (!m->o.name) {
    u8* map = NULL;
    u32 b = 0;
    b = cyg_find_buffer(m->bytes, !cyg.own, &map);
    if (!b) cy_raise(CY_E_MEMORY, NULL, "the graphics card has no room for %lld bytes", (long long)m->bytes);
    m->o.context = (i32)(cygl_last - cygl_context); /* the place, not the number of the context */
    m->o.serial = cygl_last->serial;
    m->o.name = b;
    m->o.size = m->bytes;
    m->twin = m->stale = cyg.own;
    if (!cyg.own) {
      memcpy(map, m->o.map, (size_t)m->bytes);
      m->old = m->o.map;
      m->old_pages = m->pages;
      m->pages = 0;
      m->list.data = m->o.map = map;
    }
  }
  if (m->stale && !all) {
    if (!m->blank) gl.NamedBufferSubData(m->o.name, 0, m->bytes, m->o.map);
    else if (!m->raw) gl.ClearNamedBufferData(m->o.name, 0x8236, 0x8D94, 0x1405, NULL);
  }
  m->stale = m->blank = m->raw = false;
}
/* Ordinary code is going to read, or to read and write, the elements: waits for the loops that write, or use, this memory. */
static __attribute__((noinline, unused)) void cyg_look_now(CygMem* m) {
  if (CY_UNLIKELY(cycu.on && cyg.thread != cygl_thread() && (CYG_SEEN(m->wrote) & CYG_TWIN))) { cycu_fetch(m->o.name, m->bytes, m->o.map, &m->wrote); return; } /* it stays in the list of busy cells */
  if (CY_UNLIKELY(cyg.thread != cygl_thread())) { /* another thread only waits; copies and notes are made by that of the card */
    cyg_wait(CYG_SEEN(m->wrote)); /* with a copy due this is an error with the advice to call gpu.sync() */
    return;
  }
  cyg_wait(CYG_SEEN(m->wrote) & ~CYG_TWIN);
  if (cycu.on) cycu_copies(true); /* another thread may be bringing the same numbers */
  if (CYG_SEEN(m->wrote) & CYG_TWIN && !cyg.lost) {
    cyg_context();
    gl.GetNamedBufferSubData(m->o.name, 0, m->bytes, m->o.map);
  }
  CYG_TELL(m->wrote, 0);
  if (cycu.on) cycu_copies(false);
  if (!m->used) cyg_unlink(m);
  cyg_errors();
}
static __attribute__((noinline, unused)) void cyg_touch_now(CygMem* m) {
  if (CYG_SEEN(m->wrote)) cyg_look_now(m);
  if (CY_UNLIKELY(cyg.thread != cygl_thread())) {
    if (CYG_SEEN(m->used) & CYG_TWIN && !CYG_SEEN(m->wrote)) { /* it stays in the list of busy cells, that does no harm */
      __atomic_store_n(&m->blank, false, __ATOMIC_RELAXED);
      __atomic_store_n(&m->raw, false, __ATOMIC_RELAXED);
      __atomic_store_n(&m->stale, true, __ATOMIC_RELAXED);
      __atomic_store_n(&m->used, 0, __ATOMIC_RELEASE);
    } else cyg_wait(CYG_SEEN(m->used));
    return;
  }
  m->blank = m->raw = false;
  if (m->used & CYG_TWIN) m->stale = true; /* the loops that read it have their own copy */
  else cyg_wait(m->used);
  m->used = 0;
  cyg_unlink(m);
  cyg_errors();
}
/* The processor gets everything back, so that its other threads need not wait */
static void cyg_home(void) {
  cyg_wait(cyg.issued);
  for (CygMem *m = cyg.busy, *next; m; m = next) {
    next = m->next;
    if (m->wrote) cyg_look_now(m);
    if (m->used & CYG_TWIN) continue; /* a thread that changes it has to say so */
    m->used = 0;
    cyg_unlink(m);
  }
}
CY_INLINE bool cyg_same(void* a, void* b) { return a == b; }
/* _tell and _told of gpu.cyp, when the loop runs on the processor: its threads take the iterations in order */
CYG_FN void cyg_tell(void* cell, i64 i, u64 x) { __atomic_store_n((u64*)(void*)((CygMem*)cell)->list.data + i, x, __ATOMIC_RELEASE); }
CYG_FN u64 cyg_told(void* cell, i64 i) {
  u64 x;
  while (!(x = __atomic_load_n((u64*)(void*)((CygMem*)cell)->list.data + i, __ATOMIC_ACQUIRE))) {
#if defined(__x86_64__)
    __builtin_ia32_pause();
#endif
  }
  return x;
}
CY_INLINE void cyg_look(void* cell) { CygMem* m = cell; if (CY_UNLIKELY(CYG_SEEN(m->wrote) != 0)) cyg_look_now(m); }
CY_INLINE void cyg_touch(void* cell) { CygMem* m = cell; if (CY_UNLIKELY(CYG_SEEN(m->used) != 0)) cyg_touch_now(m); }
/* The elements into a list that is there already */
CYG_FN void cyg_get(void* cell, void* to, i64 bytes) {
  cyg_look(cell);
  if (bytes > ((CygMem*)cell)->bytes) bytes = ((CygMem*)cell)->bytes;
  if (bytes > 0) memcpy(to, ((CygMem*)cell)->list.data, (size_t)bytes);
}
CYG_FN void cyg_put(void* cell, void* from, i64 bytes) {
  cyg_touch(cell);
  CyListU8* l = &((CygMem*)cell)->list;
  if (bytes > ((CygMem*)cell)->bytes) bytes = ((CygMem*)cell)->bytes;
  if (bytes > 0) memcpy(l->data, from, (size_t)bytes);
}
/* In front of ordinary parallel loops, whose threads cannot wait for the card */
CY_INLINE void cyg_settle(void) {
  if (CY_UNLIKELY(CYG_SEEN(cyg.busy) != NULL || CYG_SEEN(cyg.issued) > CYG_SEEN(cyg.done))) { cyg_sync(); if (CYG_SEEN(cyg.state) == 1 && cycu.on && !CYG_SEEN(cyg.lost) && cyg.thread == cygl_thread()) cyg_home(); }
}

/* Drawing with an array while loops run on the processor (CYPRA_GPU=0, gpu.use(False), OpenGL before 4.3): its twin gets the numbers as they are now */
static CY_COLD void cyg_show(CygMem* m) {
  if (!m->bytes || cyg.lost || (m->o.name && !m->twin) || !cygl_ready()) return;
  cyg_look(m);
  if (!m->o.name) {
    const u32 b = cyg_plain(m->bytes, NULL);
    if (!b) cy_raise(CY_E_MEMORY, NULL, "the graphics card has no room for %lld bytes", (long long)m->bytes);
    m->o.context = (i32)(cygl_last - cygl_context);
    m->o.serial = cygl_last->serial;
    m->o.name = b;
    m->o.size = m->bytes;
    m->twin = true;
  }
  gl.NamedBufferSubData(m->o.name, 0, m->bytes, m->o.map);
  m->stale = m->blank = m->raw = false;
}
/* The number of the buffer, for drawing with it */
CYG_FN i64 cyg_name(void* cell) {
  CygMem* m = cell;
  m->shown = true;
  if (CY_UNLIKELY(!cyg.shown)) {
    cyg.shown = true;
    if (cyg_on()) { cyg_context(); gl.MemoryBarrier(CYG_LOOPS | CYG_DRAWS); } /* for the loops until now */
  }
  if (!cyg_on()) cyg_show(m);
  else if (m->bytes > 0) {
    if (!m->o.name || m->stale) { cyg_context(); cyg_move_in(m, false); }
    if (m->twin) { m->used |= CYG_TWIN; cyg_link(m); }
  }
  return m->o.name;
}

CYG_FN void cyg_bind(void* cell, i64 slot) {
  CygMem* m = cell;
  const bool on = cyg_on();
  if (!on && (cyg.lost || !cygl_ready())) { if (cyg.lost) cygl_say("%s", cyg.why); cy_raise(CY_E_RUNTIME, NULL, "there is no graphics card that could read the array: %s", cygl_text); }
  if (!on && !cygl_offers(430, "ARB_shader_storage_buffer_object")) cyold_lack("arrays in drawing functions", "4.3");
  if (!cygc.slots) cygc_limits();
  if (slot < 0 || slot >= cygc.slots) cy_raise(CY_E_VALUE, NULL, "storage buffers have the numbers 0 to %d", cygc.slots - 1);
  if (!m->bytes && !cyg.dummy.name) { static const u64 none[16]; cyg.dummy.size = sizeof none; cyg.dummy.name = cyg_plain(sizeof none, none); }
  cyg_name(cell);
  cygl_bind_store(cygl_last, (u32)slot, m->bytes ? m->o.name : cyg.dummy.name, 0, m->bytes ? CYG_WHOLE(m->bytes) : cyg.dummy.size);
}

/* ------------------------------------------------------------------ lists: copied there, and back when a loop has changed them */

typedef struct { CyListU8* list; i32 part; i64 bytes; bool wrote; } CygLoan;
enum { CYG_LISTS = 16 };
typedef struct { i32 n; CygLoan at[CYG_LISTS]; } CygLists;

static CY_COLD i32 cyg_part(i64 bytes) { /* a piece of the pool that is free */
  i64 size = 65536;
  while (size < bytes) size *= 2;
  i32 best = -1;
  for (i32 round = 0; round < 2; round++) {
    for (i32 i = 0; i < cyg.parts; i++) {
      const CygPart* p = &cyg.pool[i];
      if (p->used == ~(u64)0 || p->used > cyg.done || p->size < bytes || p->size > size * 4) continue;
      if (best < 0 || p->size < cyg.pool[best].size) best = i;
    }
    if (best >= 0) return best;
    if (cyg.parts < CYG_POOL) break;
    cyg_wait(cyg.issued);
  }
  i32 k = cyg.parts;
  if (k == CYG_POOL) { /* replace one that nobody uses */
    for (k = 0; k < CYG_POOL && cyg.pool[k].used == ~(u64)0; k++) {}
    if (k == CYG_POOL) cy_raise(CY_E_RUNTIME, NULL, "too many lists are used by @gpu functions at once");
    cyg_drop(&cyg.pool[k].name);
    cyg_drop(&cyg.pool[k].twin);
  } else cyg.parts++;
  cyg.pool[k] = (CygPart){ .size = size };
  if (cygc.map) cyg.pool[k].name = cyg_buffer(size, &cyg.pool[k].map);
  if (cyg.own) cyg.pool[k].twin = cyg_plain(size, NULL);
  if ((cygc.map && !cyg.pool[k].name) || (cyg.own && !cyg.pool[k].twin)) {
    cyg_drop(&cyg.pool[k].name);
    cyg_drop(&cyg.pool[k].twin);
    cyg.pool[k] = cyg.pool[--cyg.parts];
    cy_raise(CY_E_MEMORY, NULL, "the graphics card has no room for %lld bytes", (long long)size);
  }
  return k;
}
/* Ordinary code is about to look at lists: brings back what the card has changed. */
static __attribute__((noinline, unused)) void cyg_give_back(CygLists* l) {
  bool wrote = false;
  for (i32 i = 0; i < l->n; i++) wrote |= l->at[i].wrote;
  const i32 n = l->n;
  l->n = 0;
  if (wrote && !cyg.lost) {
    if (cyg.own && cygc.map) {
      cyg_context();
      for (i32 i = 0; i < n; i++) if (l->at[i].wrote) gl.CopyNamedBufferSubData(cyg.pool[l->at[i].part].twin, cyg.pool[l->at[i].part].name, 0, 0, l->at[i].bytes);
      gl.MemoryBarrier(0x4000);
      CYG_TELL(cyg.issued, cyg.issued + 1);
    }
    cyg_wait(cyg.issued);
    for (i32 i = 0; i < n; i++) if (l->at[i].wrote && CY_LEN(l->at[i].list)) {
      const CygPart* p = &cyg.pool[l->at[i].part];
      if (p->map) memcpy(l->at[i].list->data, p->map, (size_t)l->at[i].bytes); else gl.GetNamedBufferSubData(p->twin, 0, l->at[i].bytes, l->at[i].list->data);
    }
  }
  for (i32 i = 0; i < n; i++) cyg.pool[l->at[i].part].used = cyg.issued;
  if (wrote) cyg_errors();
}
CY_INLINE void cyg_flush(CygLists* l) { if (CY_UNLIKELY(l->n)) cyg_give_back(l); }

/* ------------------------------------------------------------------ programs */

static CY_COLD void cyg_report(void) {
  fprintf(stderr, "\nloops on the graphics card (CYPRA_GPU_PROFILE)\n%10s %12s %14s %12s  %s\n", "calls", "ms", "iterations", "ns each", "loop");
  for (u32 i = 0; i < cyg.nprograms; i++) {
    const CygProgram* p = cyg.programs[i];
    if (p->calls) fprintf(stderr, "%10llu %12.3f %14llu %12.4f  %s, line %d%s\n", (unsigned long long)p->calls, p->seconds * 1e3, (unsigned long long)p->items, p->items ? p->seconds * 1e9 / (f64)p->items : 0.0,
            p->name, p->loc->line, p->careful ? "  (slow version: a number or an index did not pass the tests)" : "");
    if (p->here) fprintf(stderr, "%10llu %12s %14s %12s  %s, line %d on the processor: %s\n", (unsigned long long)p->here, "", "", "", p->name, p->loc->line, p->why ? p->why : cyg.why);
  }
}

typedef struct { u32 magic, format, size; u64 sum; } CygBinary;
static u64 cyg_sum(const u8* p, i64 n) { u64 h = 0xcbf29ce484222325ull; for (i64 i = 0; i < n; i++) h = (h ^ p[i]) * 0x100000001b3ull; return h; }

static u32 cyg_cached(const char* file) {
  FILE* f = fopen(file, "rb");
  if (!f) return 0;
  CygBinary h;
  u32 p = 0;
  if (fread(&h, sizeof h, 1, f) == 1 && h.magic == 0x31475142 && h.size < 64u << 20) {
    u8* b = malloc(h.size + 1);
    if (b && fread(b, 1, h.size, f) == h.size && cyg_sum(b, h.size) == h.sum) {
      i32 ok = 0;
      p = gl.CreateProgram();
      gl.ProgramBinary(p, h.format, b, (i32)h.size);
      gl.GetProgramiv(p, 0x8B82, &ok);
      while (gl.GetError()) {}
      if (!ok) { gl.DeleteProgram(p); p = 0; }
    }
    free(b);
  }
  fclose(f);
  return p;
}
static void cyg_keep(const char* file, u32 p) {
  i32 n = 0, got = 0;
  CygBinary h = { 0x31475142 };
  gl.GetProgramiv(p, 0x8741, &n);
  if (n <= 0 || n > 64 << 20) return;
  u8* b = malloc((size_t)n);
  if (!b) return;
  gl.GetProgramBinary(p, n, &got, &h.format, b);
  if (!gl.GetError() && got > 0) {
    h.size = (u32)got;
    h.sum = cyg_sum(b, got);
    cyg_cache_write(file, &h, sizeof h, b, (size_t)got);
  }
  free(b);
}

/* The first of the numbers for the buffers of a program: lists, views, errors, sums */
CY_INLINE i32 cyg_slot(const CygProgram* p) { const i32 n = p->bufs + p->views + 2; return cygc.slots > n ? cygc.slots - n : 0; }

static CY_COLD void cyg_enlist(CygProgram* p) { /* gives it a number, for errors and for the report */
  if (p->id || cyg.nprograms >= 4095) return;
  cyg.programs[cyg.nprograms++] = p;
  p->id = cyg.nprograms;
  if (cyg.profile && cyg.nprograms == 1) atexit(cyg_report);
}
/* The card cannot do this loop: from now on the processor does it. With CYPRA_GPU=1 it is an error */
static CY_COLD bool cyg_refuse(CygProgram* p, const char* why) {
  p->why = why;
  if (!cyg.must) return false;
  cygl_say("%s", why);
  cyg_fail("a loop cannot run on the graphics card");
}
CY_INLINE bool cyg_can_share(i64 bytes) { return !cycu.on && bytes > 0 && bytes <= cygc.shared && cygc.threads >= CYGC_BLOCK && !cygc.alone; }
static CY_COLD bool cyg_translate(CygProgram* p, i32 v) {
  p->state[v] = -1;
  cyg_enlist(p);
  if (!p->id) return cyg_refuse(p, "the program has too many loops for the card");
  const u8 lack = p->needs[v & 1] & ~cyg.has;
  if (lack) return cyg_refuse(p, lack & CYG_LONG ? "this card has no whole numbers with 64 bits" : lack & CYG_DOUBLE ? "this card has no floats with 64 bits" : "this card has no atomic operations with 64 bits");
  if (p->bufs + p->views + 2 > cygc.blocks || p->bufs > CYG_LISTS) return cyg_refuse(p, "it uses more lists and arrays than this card can reach at once");
  if (CYG_HEAD + p->bufs + p->words > cygc.words) return cyg_refuse(p, "it uses more numbers from outside than this card takes");
  if (p->watch && !cygc.map) return cyg_refuse(p, "nobody knows how long it takes, and this card could not be told to stop");
  if (cycu.on) { /* NVIDIA's cards have texts of their own */
    const bool row = p->flat || (p->ways >> (v & 1) & 1);
    const u32 side = p->axes == 2 ? 16 : 4, one[3] = { row ? CYCU_GROUP : side, row ? 1 : side, row || p->axes == 2 ? 1 : side };
    const char* t = v >= 2 && p->ptx[v] ? p->ptx[v] : p->ptx[v & 1];
    cycu_enter(); /* the list of programs moves, and another thread may start what is held back */
    p->gl[v] = t ? cycu_translate(t, cyg_slot(p), p->bufs + p->views + 1 + (p->sums > 0), CYG_HEAD + p->bufs + p->words, one) : 0;
    if (p->gl[v]) for (i32 i = 0; i < p->bufs && i < 32; i++) if (!(p->flags[i] & CYG_WRITE)) cycu.program[p->gl[v] - 1].reads |= 1u << i;
    cycu_leave();
    if (!p->gl[v]) {
      if (cyg.must) cy_raise(CY_E_RUNTIME, p->loc, "the driver of the graphics card does not accept the loop of %s():\n%s", p->name, cygl_text);
      p->why = "the driver does not accept its text (CYPRA_GPU=1 shows what it says)";
      return false;
    }
    p->state[v] = 1;
    return true;
  }
  /* the numbers of the buffers go behind the first line */
  const bool block = cyg_can_share(p->block[v & 1] ? p->room[v & 1] : 0) && !(p->asks[v & 1] & ~cyg.has);
  const char* text = block ? p->block[v & 1] : p->text[v & 1];
  p->shares[v & 1] = block;
  const i64 n = (i64)strlen(text);
  char* source = malloc((size_t)n + 128);
  if (!source) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  const i32 first = cyg_slot(p), line = (i32)(strchr(text, '\n') - text);
  const i64 size = snprintf(source, (size_t)n + 128, "%.*s\n#define SLOT %d\n#define ROWS %d\n#define NEAR %s\n#define GROUP %d%s", line, text, first, v < 2, cygc.collect ? "true" : "false", block ? CYGC_BLOCK : cygc.group, text + line);
  char file[800];
  const bool cache = gl.ProgramBinary && gl.GetProgramBinary && !cy_getenv("CYPRA_GPU_NO_CACHE") && cyg_cache_file(file, sizeof file, source, "bin");
  u32 q = cache ? cyg_cached(file) : 0;
  if (!q) {
    const i64 c = cygl_here();
    i64 s = cygl_shader(c, 0x91B9, CY_SL(source, (u64)size)); /* far more than 15 bytes */
    CyListStr none = { { CY_T_LIST_STR, 0 }, 0, 0, 0 };
    if (s) { q = (u32)cygl_link(c, &s, 1, &none, false, &none); cygl_shader_delete(c, s); }
    if (!q) {
      free(source);
      if (cyg.must) cy_raise(CY_E_RUNTIME, p->loc, "the driver of the graphics card does not accept the shader of %s():\n%s", p->name, cygl_text);
      p->why = "the driver does not accept its shader (CYPRA_GPU=1 shows what it says)";
      return false;
    }
    if (cache) cyg_keep(file, q);
  }
  free(source);
  p->gl[v] = q;
  p->state[v] = 1;
  return true;
}
/* Is it worth the way there? A loop over few elements that the processor has at hand is done there before the card has even begun. The answer depends only on
   the sizes, on where the newest numbers are and on what was measured once, never on the clock: a program always takes the same way. Ordinary loops reach about half
   of what was measured for the processor. Only half of the wait counts, because the next loops may follow to the card before anybody waits. */
static __attribute__((noinline)) bool cyg_worth(CygProgram* p, f64 items, f64 lists) {
  const f64 work = items * p->effort, all = 2 * work / cygc.host + 1e-5, one = 2 * work * (f64)CYGC_THREADS / cygc.host;
  return cygc.wait * 0.5 + work / cygc.rate + lists * 2 / (cygc.reads_host > 0 && cygc.reads_host < 1e10 ? cygc.reads_host : 1e10) < (one < all ? one : all);
}
/* Can and should the loop run there? largest: bytes of the largest list or array, lists: bytes of all lists, away: the card has the newest numbers of something */
CY_INLINE bool cyg_ready(CygProgram* p, i64 items, i64 largest, i64 lists, bool away) {
  if (!cyg_on()) return false;
  if (CY_UNLIKELY(p->state[0] < 0)) { p->here++; return false; }
  cyg_errors();
  if (CY_UNLIKELY(largest > cygc.block - 7)) { cyg_enlist(p); p->here++; return cyg_refuse(p, "a list or an array is larger than what a program can reach on this card"); }
  if (cyg.always) return true;
  if (cyg.weak || (!away && !p->heavy && cygc.measured && !cyg_worth(p, (f64)items, (f64)lists))) {
    if (CY_UNLIKELY(!p->id)) cyg_enlist(p);
    p->here++;
    if (!p->why && !cyg.weak) p->why = "short loops are faster there";
    return false;
  }
  return true;
}
/* The newest numbers of an array are on the card, or the card is still using what the loop would change, or a picture is drawn with it */
CY_INLINE bool cyg_away(const CygMem* m, bool write) { return m->wrote || (write && m->used && !m->blank) || m->shown; }

/* ------------------------------------------------------------------ one call */

typedef struct {
  CygProgram* p;
  CygLists* lists;
  CyGlContext* x;
  i32 v;
  u32* w;                                  /* the numbers for the program, in the order of its w_ */
  struct { u32 name; i64 bytes; } buf[32];
  CygMem* mem[32];
  const u32* red;
  i64 groups;
  bool steps;                              /* p->steps may be used: both arrays have the size of the loop, */
  i64 rows, cols;                          /* which is this */
  bool own;                                /* p->own may be used: its own loops are short */
} CygCall;

/* row: the iterations of the innermost loop */
CYG_FN bool cyg_begin(CygCall* c, CygProgram* p, bool fast, i64 row, CygLists* lists, u32* w) {
  c->p = p;
  c->v = (!fast || cyg.slow) + (p->flat && p->axes > 1 && row < 512 && row % cygc.group ? 2 : 0);
  c->lists = lists;
  c->w = w;
  c->x = cyg_context();
  c->steps = c->own = false;
  memset(c->mem, 0, sizeof c->mem);
  if (CY_UNLIKELY(!p->state[c->v]) && !cyg_translate(p, c->v)) { p->here++; return false; }
  if (lists && lists->n + p->bufs > CYG_LISTS) cyg_give_back(lists); /* room for all lists of this loop */
  p->careful += c->v & 1;
  return p->state[c->v] > 0;
}
/* Array number i of the program */
CYG_FN void cyg_array(CygCall* c, i32 i, void* cell, i64 items) {
  CygMem* m = cell;
  c->w[CYG_HEAD + i] = (u32)CY_LEN(&m->list);
  if (!m->bytes) { c->buf[i].name = cyg.dummy.name; c->buf[i].bytes = 65536; return; }
  if (CY_UNLIKELY(!m->o.name || m->stale)) cyg_move_in(m, (c->p->flags[i] & CYG_COVER) && items == CY_LEN(&m->list));
  c->buf[i].name = m->o.name;
  c->buf[i].bytes = CYG_WHOLE(m->bytes);
  if (CY_UNLIKELY(!m->link)) cyg_link(m);
  c->mem[i] = m;
}
/* List number i; all: the loop writes every element, so the old ones are not needed there */
CYG_FN void cyg_borrow(CygCall* c, i32 i, void* list, i64 size, i64 items) {
  CyListU8* l = list;
  const i64 n = l ? CY_LEN(l) : 0, bytes = n * size;
  const u8 f = c->p->flags[i];
  c->w[CYG_HEAD + i] = (u32)n;
  if (!bytes) { c->buf[i].name = cyg.dummy.name; c->buf[i].bytes = 65536; return; }
  CygLists* t = c->lists;
  i32 k = 0;
  while (k < t->n && t->at[k].list != l) k++;
  if (k < t->n && t->at[k].bytes != bytes) { cyg_give_back(t); k = 0; }
  if (k == t->n) {
    const i32 part = cyg_part(bytes);
    cyg.pool[part].used = ~(u64)0;
    t->at[k] = (CygLoan){ l, part, bytes, false };
    t->n = k + 1;
    if (!((f & CYG_COVER) && items == n)) {
      if (!cygc.map) gl.NamedBufferSubData(cyg.pool[part].twin, 0, bytes, l->data); else memcpy(cyg.pool[part].map, l->data, (size_t)bytes);
      if (cyg.own && cygc.map) gl.CopyNamedBufferSubData(cyg.pool[part].name, cyg.pool[part].twin, 0, 0, bytes);
    }
  }
  if (f & CYG_WRITE) t->at[k].wrote = true;
  c->buf[i].name = cyg.own ? cyg.pool[t->at[k].part].twin : cyg.pool[t->at[k].part].name;
  c->buf[i].bytes = CYG_WHOLE(bytes);
}

/* The system resets a card that is busy for two seconds, and the picture on the screen stands still so long. So somebody watches the clock: starts
   that are not done after a second are told to end. Their loops look at the memory of err from time to time. */
static i64 cyg_ms(void) {
#ifdef _WIN32
  return (i64)GetTickCount64();
#else
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (i64)t.tv_sec * 1000 + t.tv_nsec / 1000000;
#endif
}
static void cyg_stop(u32 upto) { for (i32 i = 0; i < CYG_LINES; i++) cyg.err[16 + i * 16] = upto; }
#ifdef _WIN32
static DWORD WINAPI cyg_watch(void* unused) {
#else
static void* cyg_watch(void* unused) {
#endif
  (void)unused;
  u32 told = 0;
  for (;;) {
#ifdef _WIN32
    Sleep(50);
#else
    usleep(50000);
#endif
    const u32 w = cyg.watch;
    if (w && w != told && cyg_ms() - cyg.since > 1000) { cyg_stop(w); told = w; }
  }
  return 0;
}
static CY_COLD void cyg_watch_start(void) {
  cyg.watched = true;
#ifdef _WIN32
  HANDLE t = CreateThread(NULL, 65536, cyg_watch, NULL, 0, NULL);
  if (t) CloseHandle(t);
#else
  pthread_t t;
  if (!pthread_create(&t, NULL, cyg_watch, NULL)) pthread_detach(t);
#endif
}

/* A part of the iterations: count[d] from first[d] on. In a flat program the parts are rows of the first dimension. */
typedef struct { i64 first[3], count[3]; } CygSpan;
/* Does every iteration get a block of threads for itself? */
CY_INLINE bool cyg_blocks(const CygCall* c) { return cycu.on ? (c->p->ways >> (c->v & 1) & 1) : c->p->shares[c->v & 1]; }
static void cyg_shape(const CygCall* c, const CygSpan* s, u32 g[3]) { /* how many groups it takes */
  const i32 axes = c->p->axes;
  g[0] = g[1] = g[2] = 1;
  if (cyg_blocks(c)) {
    const i64 n = s->count[0] * s->count[1] * s->count[2];
    g[1] = (u32)((n + 65534) / 65535);
    g[0] = (u32)((n + g[1] - 1) / g[1]);
  } else if (c->p->flat) {
    const i64 row = s->count[axes - 1], rows = s->count[0] * s->count[1] * s->count[2] / row, batch = c->w[7];
    const i64 one = cygc.group, many = axes > 1 ? s->count[axes - 2] : 1;
    /* with eight rows for a thread (RUN in glsl.rs) a block is a piece of a row and the seven below it */
    const i64 n = axes > 1 && c->v < 2 && batch == 8 && cycu.on && c->p->ways & 8 ? rows / many * ((many + 7) / 8) * ((row + one - 1) / one)
      : ((axes > 1 && c->v < 2 ? rows * ((row + one - 1) / one) : (rows * row + one - 1) / one) + batch - 1) / batch;
    g[1] = (u32)((n + 65534) / 65535);
    g[0] = (u32)((n + g[1] - 1) / g[1]);
  } else {
    const i64 size = axes == 2 ? cycu.on ? 16 : 8 : 4;
    for (i32 d = 0; d < axes; d++) g[axes - 1 - d] = (u32)((s->count[d] + size - 1) / size);
  }
}
static void cyg_start(CygCall* c, const CygSpan* s) {
  u32 g[3];
  cyg_shape(c, s, g);
  for (i32 d = 0; d < c->p->axes; d++) {
    c->w[2 * d] = (u32)s->first[d];
    c->w[2 * d + 1] = (u32)(s->first[d] + s->count[d]);
  }
  c->w[8] = g[0];
  c->w[10] = ++cyg.starts;
  if (CY_UNLIKELY(!(cyg.starts & 0x3FFFFFFF))) cyg_stop(cyg.starts - 1); /* they are compared by their distance */
  if (c->p->watch) {
    if (!cyg.watched) cyg_watch_start();
    if (!cyg.watch) cyg.since = cyg_ms();
    cyg.watch_issue = cyg.issued;
    cyg.watch = cyg.starts;
  }
  gl.ProgramUniform1uiv(c->p->gl[c->v], 0, CYG_HEAD + c->p->bufs + c->p->words, c->w);
  gl.DispatchCompute(g[0], g[1], g[2]);
  gl.MemoryBarrier(cyg.shown ? CYG_LOOPS | CYG_DRAWS : CYG_LOOPS);
  c->w[6] += g[0] * g[1] * g[2];
}
static f64 cyg_timed(CygCall* c, const CygSpan* s) { /* starts it, waits and returns the seconds on the card */
  u64 a = 0, b = 0;
  gl.QueryCounter(cyg.timer[0], 0x8E28);
  cyg_start(c, s);
  gl.QueryCounter(cyg.timer[1], 0x8E28);
  gl.Flush();
  gl.GetQueryObjectui64v(cyg.timer[0], 0x8866, &a);
  gl.GetQueryObjectui64v(cyg.timer[1], 0x8866, &b);
  cyg.watch = 0;
  cyg.watch_cost = 0;
  return b > a ? (f64)(b - a) * 1e-9 : 0.0;
}

/* Runs the loop over n0 x n1 x n2 iterations. */
CYG_FN void cyg_run(CygCall* c, i64 n0, i64 n1, i64 n2) {
  CygProgram* p = c->p;
  const i32 bufs = p->bufs;
  CygSpan s = { { 0, 0, 0 }, { n0, n1, n2 } };
  const i64 items = n0 * n1 * n2, inner = n1 * n2;
  cygl_bind_program(c->x, p->gl[c->v]);
  i32 b = cyg_slot(p);
  for (i32 i = 0; i < bufs; i++) cygl_bind_store(c->x, (u32)b++, c->buf[i].name, 0, c->buf[i].bytes);
  for (i32 i = 0; i < bufs; i++) if (p->flags[i] & CYG_VIEW) cygl_bind_store(c->x, (u32)b++, c->buf[i].name, 0, c->buf[i].bytes);
  cygl_bind_store(c->x, (u32)b++, cyg.err_name, 0, 64 + CYG_LINES * 64);
  c->w[6] = 0;
  c->w[7] = 1;
  c->w[9] = (p->id - 1) << 13 | ((u32)c->v & 1) << 12;
  const i64 one = cygc.group;
  if (p->sums) while (items / one / c->w[7] > 65535) c->w[7] *= 2; /* few results to add up */
  if (cycu.on && p->sums && p->axes == 1) while (items / one / c->w[7] > 4096 && c->w[7] < 64) c->w[7] *= 2; /* to start a block takes longer than some more numbers */
  if (cycu.on && p->ways & 8 && c->v < 2 && p->axes > 1 && (cyg.always || items / one > 1024)) c->w[7] = 8; /* a thread calculates eight rows, see RUN in glsl.rs */
  /* ... or two neighbours in one inner loop, see pair.rs: when 32 * 4 * units threads are busy with half as many, and some more are there for the time that they wait */
  if (cycu.on && p->ways & 8 && c->v < 2 && p->axes == 1 && (cyg.always || items >= (i64)cycu.units * 384)) c->w[7] = 2;
  if (cycu.on ? p->ways & 4 : p->gathers && cygc.collect) while (items / one / c->w[7] > 1024 && c->w[7] < 256) c->w[7] *= 2; /* much to collect before it goes to the list */
  /* the longest side is cut when one start would take too long; the other sides stay whole. In a flat program that is the first one. */
  i32 side = 0;
  if (!p->flat) for (i32 d = 1; d < p->axes; d++) if (s.count[d] > s.count[side]) side = d;
  const i64 n = s.count[side], other = items / n, unit = !p->flat ? p->axes == 2 ? cycu.on ? 16 : 8 : 4 : p->axes == 1 ? one * (i64)c->w[7] : 1;
  if (p->sums) {
    const i64 row = p->axes == 1 ? one : p->axes == 2 ? n1 : n2, whole = items / row * ((row + one - 1) / one) / c->w[7], bytes = (whole + whole / 16 + 4096) * p->sums * 8;
    if (cyg.sums.size < bytes) {
      if (cyg.sums.name) { cyg_wait(cyg.issued); cyg_drop(&cyg.sums.name); if (!cygc.map) free(cyg.sums.map); }
      i64 size = 65536;
      while (size < bytes) size *= 2;
      if (cygc.map) cyg.sums.name = cyg_buffer(size, &cyg.sums.map);
      else cyg.sums.name = (cyg.sums.map = malloc((size_t)size)) ? cyg_plain(size, NULL) : 0;
      if (!cyg.sums.name) { cyg.sums.size = 0; cy_raise(CY_E_MEMORY, NULL, "the graphics card has no room for the results of a loop"); }
      cyg.sums.size = size;
    }
    cygl_bind_store(c->x, (u32)b++, cyg.sums.name, 0, cyg.sums.size);
  }
  for (i32 i = 0; i < bufs + p->words; i++) { /* larger numbers may mean more work */
    const u32 x = c->w[CYG_HEAD + i];
    if (x / 2 > p->peak[i] + 32) { p->peak[i] = x; p->cost = 0; }
  }
  CYG_TELL(cyg.issued, cyg.issued + 1);
  p->calls++;
  p->items += (u64)items;
  /* About 40 ms of work are given to the card at once: the system resets one that is busy for two seconds, and the screen stands still so long. */
  const f64 step = 0.04;
  const i64 most = ((i64)0x7FFF0000 / (p->flat ? inner : 1)) / unit * unit; /* a flat program counts with 32 bits */
  if (p->watch) {
    /* not too much work in the queue, so that the clock means something */
    cyg.watch_cost += p->cost * (f64)items;
    if (cyg.watch && cyg.watch_cost > 0.1) { cyg_wait(cyg.issued - 1); cyg_errors(); }
  }
  /* several rounds of this loop may run together (gpucuda.h); it wants to know what the arrays hold */
  const u32 from = c->steps ? c->buf[p->steps->from].name : 0, to = c->steps ? c->buf[p->steps->to].name : 0;
  const bool steps = c->steps && cycu.on;
  if (steps && !p->steps->makes) {
    const CygMem* m = c->mem[p->steps->from];
    if (m && m->twin && !m->wrote) cycu_look(from, m->o.map, m->bytes); /* both sides have the same numbers */
  }
  const bool small = steps && cycu_is_small(p->steps, from);
  const bool feel = p->heavy && (p->cost == 0.0 || p->cost * (f64)items > 2.5 * step);
  if (feel || n > most) {
    i64 rows = most;
    const i64 least = (4096 * (i64)c->w[7] / other + 1 + unit - 1) / unit * unit; /* some full groups */
    if (feel) {
      rows = p->cost > 0.0 ? (i64)(step / (p->cost * (f64)other)) / unit * unit : least;
      if (rows < least) rows = least;
      if (p->flat == 0 && rows < unit) rows = unit;
      if (rows > most) rows = most;
    }
    while (s.first[side] < n) {
      s.count[side] = rows < n - s.first[side] ? rows : n - s.first[side];
      if (feel) {
        const f64 t = cyg_timed(c, &s), one = t / ((f64)s.count[side] * (f64)other);
        p->seconds += t;
        if ((t > 1e-4 || p->cost == 0.0) && one > p->cost) p->cost = one;
        if (t * 4 < step) rows *= t * 32 < step ? 8 : 2; else if (t > step) rows = rows / 2 / unit * unit;
        if (rows < unit) rows = unit;
        if (rows > most) rows = most;
      } else cyg_start(c, &s);
      s.first[side] += s.count[side];
    }
    if (feel && p->cost == 0.0) p->cost = 1e-12;
  } else if (cyg.profile) p->seconds += cyg_timed(c, &s);
  else {
    if (steps && !cyg.slow) cycu_offer(p->steps, from, to, c->rows, c->cols);
    if (c->own && cycu.on && !(c->v & 1)) { /* a thread of this text takes one iteration */
      const u32 w7 = c->w[7];
      u32 g[3];
      c->w[7] = 1;
      cyg_shape(c, &s, g);
      c->w[7] = w7;
      cycu_offer_own(p->own, c->v >> 1, g, items, p->cost, (f64)p->effort);
    }
    cyg_start(c, &s);
  }
  if (steps) cycu_written(p->steps, to, small);
  for (i32 i = 0; i < bufs; i++) if (c->mem[i]) {
    CygMem* m = c->mem[i];
    CYG_TELL(m->used, cyg.issued | (m->twin ? CYG_TWIN : 0));
    if (p->flags[i] & CYG_WRITE) CYG_TELL(m->wrote, m->used);
  }
  if (p->sums) {
    cyg_wait(cyg.issued);
    c->groups = c->w[6];
    if (!cygc.map) gl.GetNamedBufferSubData(cyg.sums.name, 0, c->groups * p->sums * 8, cyg.sums.map);
    c->red = (const u32*)(const void*)cyg.sums.map;
  } else if ((cyg.issued & 15) == 0 && !cycu_holds() && cygc_now() - cyg.sent > 300000) {
    /* the card should begin while the program goes on; but handing over the work costs more than many starts, so not too often */
    cyg_mark();
    gl.Flush();
    cyg.sent = cygc_now();
  }
}
/* Result number j of group g */
CY_INLINE i64 cyg_int(const CygCall* c, i64 g, i32 j) { i64 v; memcpy(&v, c->red + (g * c->p->sums + j) * 2, 8); return v; }
CY_INLINE f64 cyg_f64(const CygCall* c, i64 g, i32 j) { f64 v; memcpy(&v, c->red + (g * c->p->sums + j) * 2, 8); return v; }
CY_INLINE f32 cyg_f32(const CygCall* c, i64 g, i32 j) { f32 v; memcpy(&v, c->red + (g * c->p->sums + j) * 2, 4); return v; }

/* The loop runs on the processor: arrays are waited for once, not at every access. */
CYG_FN void cyg_host(void* cell, bool write) { if (write) cyg_touch(cell); else cyg_look(cell); }
CY_INLINE __int128 cyg_quot(__int128 a, __int128 b) { if (b < 1) return 0; const __int128 q = a / b; return q - (a % b != 0 && a < 0); }

/* ------------------------------------------------------------------ for gpu.cyp */

CYG_FN bool cyg_available(void) { return cyg_on(); }
CYG_FN CyR cyg_about(i64 what) {
  const bool on = cyg_on(); /* asks the card, if nobody has done it before */
  if (what == 9) return cy_r(cy_str_z(cyg.why));
  if (!on) return cy_r(CY_S_EMPTY);
  cyg_context();
  return cy_r(cy_str_z(gl.GetString(what == 0 ? 0x1F01 : what == 1 ? 0x1F00 : 0x1F02)));
}
/* A number that was measured or that the driver has told */
CYG_FN f64 cyg_number(i64 what) {
  if (!cyg_on()) return 0;
  const f64 v[] = { cyg.own, cygc.reads_host, cygc.reads_own, cygc.rate, cygc.host, cygc.wait, cygc.group, cygc.poll, cygc.map, cygc.blocks, (f64)cygc.block, cyg.has, cyold.version, cyg.weak, (f64)cyg.issued, (f64)cycu.units, (f64)cycu.room, (f64)cycu.regs, (f64)cycu.threads, (f64)cycu.l2 };
  return what >= 0 && what < (i64)(sizeof v / sizeof *v) ? v[what] : 0;
}
/* Numbers that gpu.cyp has measured on this card with its own loops, kept for all programs like those of gpucard.h. 1: from so many bytes of both matrices on
   a product is quicker with blocks. Below 0: nobody has measured it yet. CYPRA_GPU_LIMITS=blocks_from=N says it for a test */
static CY_COLD bool cyg_kept_file(char* file, size_t n, i64 what) {
  char text[80];
  snprintf(text, sizeof text, "kept 2, %lld, %d", (long long)what, cygc.group);
  return !cy_getenv("CYPRA_GPU_NO_CACHE") && cyg_cache_file(file, n, text, "card");
}
CYG_FN f64 cyg_kept(i64 what) {
  char file[800];
  const char* e = what == 1 && cyg_on() ? cygc_limit("blocks_from") : NULL;
  if (e) return atof(e);
  if (!cyg_on() || !cyg_kept_file(file, sizeof file, what)) return -1;
  FILE* f = fopen(file, "rb");
  f64 v = -1;
  if (f) { if (fscanf(f, "%lf", &v) != 1) v = -1; fclose(f); }
  return v;
}
CYG_FN void cyg_kept_is(i64 what, f64 v) {
  char file[800], text[64];
  if (cyg_on() && cyg_kept_file(file, sizeof file, what)) cyg_cache_write(file, NULL, 0, text, (size_t)snprintf(text, sizeof text, "%.17g\n", v));
}
CYG_FN f64 cyg_clock(void) { return (f64)cygc_now() * 1e-9; }
/* Can loops on this card wait for numbers of other iterations? Only NVIDIA's cards promise that all blocks of a start go on */
CYG_FN bool cyg_teams(void) { return cyg_on() && cycu.on && !cyg.slow; }
/* Can the threads of a block share lists of so many bytes, and is that worth it on this card? (The text needs a little more, for stopping together: a loop that only
   nearly fits would get lists for every single thread, and a driver takes minutes to translate that) */
CYG_FN bool cyg_shares(i64 bytes) { return cyg_on() && !cyg.slow && (cycu.on || cyg_can_share(bytes + 64)); }
CYG_FN bool cyg_longs(void) { return cycu.on || (cygl_ready() && cygl_extension("ARB_gpu_shader_int64")); }
CYG_FN CyR cyg_processor(void) {
#ifdef CY_CPU_DESCRIBE
  return cy_r(cy_str_z(cy_cpu_describe()));
#else
  return cy_r(CY_S_EMPTY);
#endif
}
/* All loops go to the card, also where the processor would be faster: for tests */
CYG_FN bool cyg_all(bool on) { const bool old = cyg_on() && cyg.always; cyg.always = on; return old; }
CYG_FN bool cyg_switch(bool on) { const bool old = !cyg.off; if (!on) cyg_settle(); CYG_TELL(cyg.off, !on); return old; }
/* What the functions for shaders mean on the processor */
CYG_FN void cyg_discard(void) {}
CYG_FN f32 cyg_dfdx(f32 x) { (void)x; return 0; }
CYG_FN f32 cyg_dfdy(f32 x) { (void)x; return 0; }
CYG_FN f32 cyg_fwidth(f32 x) { (void)x; return 0; }
CYG_FN f32 cyg_pixel_x(void) { return 0.5f; }
CYG_FN f32 cyg_pixel_y(void) { return 0.5f; }
CYG_FN i64 cyg_vertex(void) { return 0; }
CYG_FN i64 cyg_instance(void) { return 0; }
CYG_FN i64 cyg_drawing(void) { return 0; }
CYG_FN bool cyg_front(void) { return true; }
#endif
