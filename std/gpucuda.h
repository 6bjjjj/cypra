/* NVIDIA's cards without OpenGL: a part of gpu.h. The compiler writes every loop a second time as PTX (compiler/src/gpu/ptx.rs), and the library that comes with every
   driver of NVIDIA (libcuda.so.1, nvcuda.dll) translates and starts it. It is opened when the program runs; nothing of NVIDIA is needed for building.
   gpu.h keeps speaking the words of OpenGL: this file puts functions into the table `gl` that do the same with CUDA. Buffers are numbers, a mark in the stream of
   commands is an event, and the loops get the addresses of their buffers as parameters.
   Programs that draw (module moderngl) stay with OpenGL, which can draw with the arrays. CYPRA_GPU_WAY=opengl in the environment does that for all programs. */
#ifndef CY_GPUCUDA_H
#define CY_GPUCUDA_H
#ifndef CYG_DRAWS_TOO
#define CYG_DRAWS_TOO 0
#endif

#define CYCU_FUNCTIONS(F) \
  F(cuInit, (u32)) F(cuDriverGetVersion, (i32*)) F(cuDeviceGetCount, (i32*)) F(cuDeviceGet, (i32*, i32)) F(cuDeviceGetName, (char*, i32, i32)) F(cuDeviceTotalMem_v2, (size_t*, i32)) \
  F(cuDeviceGetAttribute, (i32*, i32, i32)) F(cuDevicePrimaryCtxRetain, (void**, i32)) F(cuCtxSetCurrent, (void*)) F(cuCtxSetLimit, (i32, size_t)) F(cuCtxSynchronize, (void)) \
  F(cuModuleLoadDataEx, (void**, const void*, u32, i32*, void**)) F(cuModuleGetFunction, (void**, void*, const char*)) F(cuFuncGetAttribute, (i32*, i32, void*)) F(cuModuleUnload, (void*)) \
  F(cuMemAlloc_v2, (u64*, size_t)) F(cuMemFree_v2, (u64)) F(cuMemHostAlloc, (void**, size_t, u32)) F(cuMemFreeHost, (void*)) F(cuMemHostGetDevicePointer_v2, (u64*, void*, u32)) \
  F(cuMemcpyHtoD_v2, (u64, const void*, size_t)) F(cuMemcpyDtoH_v2, (void*, u64, size_t)) F(cuMemcpyDtoD_v2, (u64, u64, size_t)) F(cuMemsetD32_v2, (u64, u32, size_t)) \
  F(cuLaunchKernel, (void*, u32, u32, u32, u32, u32, u32, u32, void*, void**, void**)) \
  F(cuEventCreate, (void**, u32)) F(cuEventRecord, (void*, void*)) F(cuEventQuery, (void*)) F(cuEventSynchronize, (void*)) F(cuEventElapsedTime, (f32*, void*, void*)) F(cuEventDestroy_v2, (void*))
#ifdef _WIN32
#define CYCU_API __stdcall
#else
#define CYCU_API
#endif
#define CYCU_MEMBER(name, params) i32 (CYCU_API *name) params;

typedef struct { u64 at; void* host; i64 size; u8 small; /* all its bytes are less than this; 0: nobody knows */ } CycuBuf;
/* The driver needs a sixth of a millisecond for new memory, as long as three small loops, and `c = a * b + d` makes new arrays. So it is asked for large pieces, and
   arrays get a part of one. Everything that the card does is in one stream: what comes later finds the memory free, nobody has to wait for that. */
typedef struct { u64 at; i64 size, used; } CycuSlab;
typedef struct { u64 at; i64 size; i32 slab; } CycuGap;
enum { CYCU_SLAB = 32 << 20, CYCU_IDLE = 256 << 20, CYCU_ALIGN = 512 /* together() in ptx.rs wants 256 */ };
typedef struct { void *module, *f; i32 first, params; u32 block[3]; u32* w; i32 words; u32 reads; /* bits: buffers that it does not change */ } CycuProgram;
enum { CYCU_SLOTS = 80, CYCU_GROUP = 256 /* as GROUP in ptx.rs */ };
CY_ONE struct {
  bool on;
  i32 units;                                                            /* so many blocks run at the same time */
  i32 room, regs, threads, l2;                                          /* of a unit: bytes of shared memory, registers of 32 bits, threads that live in it; bytes of the L2 */
  void* context;
  char name[128], version[64];
  CycuBuf* buf; u32 bufs, buf_cap, *free_buf, free_bufs, free_cap;     /* number 0 is no buffer */
  CycuProgram* program; u32 programs;
  u64 store[CYCU_SLOTS];
  u32 bound[CYCU_SLOTS];                                                /* ... and the numbers of these buffers */
  u32 now;                                                              /* the program that is bound */
  void* event[128]; u32 events;                                         /* those that nobody uses */
  CycuSlab* slab; i32 slabs, slab_cap;
  CycuGap* gap; i32 gaps, gap_cap;                                      /* by address */
  i64 idle;                                                             /* bytes of slabs that nobody uses at all */
  void* query[64]; u32 queries;
  u32 error; bool lost;
  CYCU_FUNCTIONS(CYCU_MEMBER)
} cycu;
#ifndef _WIN32
CY_ONE pthread_mutex_t cycu_lock;                                       /* zero is a lock that is free, on all systems that we know */
#endif

static bool cycu_ok(i32 r) {
  if (CY_LIKELY(!r)) return true;
  if (r == 2) cycu.error = 0x505; /* no memory */
  else {
    cycu.error = 0x502;
    if (r == 214 || r == 219 || r == 220 || (r >= 700 && r < 800)) cycu.lost = true; /* nothing works any more in this context */
    cygl_say("CUDA error %d", r);
  }
  return false;
}
static void cycu_enter(void);
static void cycu_leave(void);
static CycuBuf* cycu_buf(u32 n) { return &cycu.buf[n < __atomic_load_n(&cycu.bufs, __ATOMIC_RELAXED) ? n : 0]; }

static u32 CYGL_API cycu_GetError(void) { const u32 e = cycu.error; cycu.error = 0; return e; }
static const char* CYGL_API cycu_GetString(u32 what) { return what == 0x1F00 ? "NVIDIA Corporation" : what == 0x1F01 ? cycu.name : cycu.version; }
static void CYGL_API cycu_CreateBuffers(i32 n, u32* out) {
  for (i32 i = 0; i < n; i++) {
    if (cycu.free_bufs) { out[i] = cycu.free_buf[--cycu.free_bufs]; continue; }
    if (cycu.bufs >= cycu.buf_cap) {
      const u32 cap = cycu.buf_cap ? cycu.buf_cap * 2 : 256;
      cycu_enter(); /* the list moves: see cycu_fetch */
      CycuBuf* b = realloc(cycu.buf, cap * sizeof *b);
      if (!b) { cycu_leave(); cycu.error = 0x505; out[i] = 0; continue; }
      memset(b + cycu.buf_cap, 0, (cap - cycu.buf_cap) * sizeof *b);
      cycu.buf = b;
      cycu.buf_cap = cap;
      if (!cycu.bufs) cycu.bufs = 1;
      cycu_leave();
    }
    out[i] = __atomic_fetch_add(&cycu.bufs, 1, __ATOMIC_RELAXED);
  }
}
static bool cycu_room(void** list, i32* cap, i32 n, size_t size) { /* for one element more */
  if (n < *cap) return true;
  void* p = realloc(*list, (size_t)(*cap ? *cap * 2 : 64) * size);
  if (!p) return false;
  *list = p;
  *cap = *cap ? *cap * 2 : 64;
  return true;
}
static void cycu_no_gap(i32 i) { memmove(cycu.gap + i, cycu.gap + i + 1, (size_t)(--cycu.gaps - i) * sizeof *cycu.gap); }
static void cycu_drop_slab(i32 k) { /* nobody uses it: its gap is all of it */
  for (i32 i = 0; i < cycu.gaps; i++) if (cycu.gap[i].slab == k) { cycu_no_gap(i); break; }
  cycu.cuMemFree_v2(cycu.slab[k].at);
  cycu.idle -= cycu.slab[k].size;
  cycu.slab[k] = (CycuSlab){ 0, 0, 0 };
}
static bool cycu_new_slab(i64 size) {
  i32 k = 0;
  while (k < cycu.slabs && cycu.slab[k].at) k++;
  if (!cycu_room((void**)&cycu.slab, &cycu.slab_cap, cycu.slabs, sizeof *cycu.slab) || !cycu_room((void**)&cycu.gap, &cycu.gap_cap, cycu.gaps, sizeof *cycu.gap)) return false;
  u64 at = 0;
  if (cycu.cuMemAlloc_v2(&at, (size_t)size)) return false;
  if (k == cycu.slabs) cycu.slabs++;
  cycu.slab[k] = (CycuSlab){ at, size, 0 };
  cycu.idle += size;
  i32 i = 0;
  while (i < cycu.gaps && cycu.gap[i].at < at) i++;
  memmove(cycu.gap + i + 1, cycu.gap + i, (size_t)(cycu.gaps++ - i) * sizeof *cycu.gap);
  cycu.gap[i] = (CycuGap){ at, size, k };
  return true;
}
static u64 cycu_take(i64 size) { /* 0: there is no memory */
  size = (size + CYCU_ALIGN - 1) / CYCU_ALIGN * CYCU_ALIGN;
  for (i32 way = 0; way < 4; way++) {
    i32 best = -1;
    for (i32 i = 0; i < cycu.gaps; i++) if (cycu.gap[i].size >= size && (best < 0 || cycu.gap[i].size < cycu.gap[best].size)) best = i;
    if (best >= 0) {
      CycuGap* g = &cycu.gap[best];
      CycuSlab* s = &cycu.slab[g->slab];
      const u64 at = g->at;
      if (!s->used) cycu.idle -= s->size;
      s->used += size;
      g->at += (u64)size;
      g->size -= size;
      if (!g->size) cycu_no_gap(best);
      return at;
    }
    /* a large piece; only what is needed; the same without the pieces that nobody uses */
    if (way == 0 && size < CYCU_SLAB && cycu_new_slab(CYCU_SLAB)) continue;
    if (way <= 1 && cycu_new_slab(size)) continue;
    if (way == 2) for (i32 k = 0; k < cycu.slabs; k++) if (cycu.slab[k].at && !cycu.slab[k].used) cycu_drop_slab(k);
    if (way == 2 && !cycu_new_slab(size)) break;
  }
  return 0;
}
static void cycu_give(u64 at, i64 size) {
  size = (size + CYCU_ALIGN - 1) / CYCU_ALIGN * CYCU_ALIGN;
  i32 k = 0;
  while (k < cycu.slabs && !(cycu.slab[k].at && at >= cycu.slab[k].at && at < cycu.slab[k].at + (u64)cycu.slab[k].size)) k++;
  if (k == cycu.slabs || !cycu_room((void**)&cycu.gap, &cycu.gap_cap, cycu.gaps, sizeof *cycu.gap)) return;
  i32 i = 0;
  while (i < cycu.gaps && cycu.gap[i].at < at) i++;
  const bool left = i > 0 && cycu.gap[i - 1].slab == k && cycu.gap[i - 1].at + (u64)cycu.gap[i - 1].size == at;
  const bool right = i < cycu.gaps && cycu.gap[i].slab == k && at + (u64)size == cycu.gap[i].at;
  if (left) {
    cycu.gap[i - 1].size += size;
    if (right) { cycu.gap[i - 1].size += cycu.gap[i].size; cycu_no_gap(i); }
  } else if (right) {
    cycu.gap[i].at = at;
    cycu.gap[i].size += size;
  } else {
    memmove(cycu.gap + i + 1, cycu.gap + i, (size_t)(cycu.gaps++ - i) * sizeof *cycu.gap);
    cycu.gap[i] = (CycuGap){ at, size, k };
  }
  if (!(cycu.slab[k].used -= size)) {
    cycu.idle += cycu.slab[k].size;
    if (cycu.idle > CYCU_IDLE) cycu_drop_slab(k);
  }
}
static void cycu_release(CycuBuf* b) {
  if (b->host) cycu.cuMemFreeHost(b->host); else if (b->at) cycu_give(b->at, b->size);
  *b = (CycuBuf){ 0, NULL, 0 };
}
static void CYGL_API cycu_NamedBufferStorage(u32 n, i64 size, const void* data, u32 flags) {
  if (!n) return;
  CycuBuf* b = cycu_buf(n);
  cycu_release(b);
  if (flags & 0x40) { /* both sides see it all the time */
    if (!cycu_ok(cycu.cuMemHostAlloc(&b->host, (size_t)size, 2))) { b->host = NULL; return; }
    if (!cycu_ok(cycu.cuMemHostGetDevicePointer_v2(&b->at, b->host, 0))) { cycu_release(b); return; }
    if (data) memcpy(b->host, data, (size_t)size);
  } else {
    if (size < 1) size = 1;
    if (!(b->at = cycu_take(size))) { cycu_ok(2); return; }
    if (data) cycu_ok(cycu.cuMemcpyHtoD_v2(b->at, data, (size_t)size));
  }
  b->size = size;
}
static void* CYGL_API cycu_MapNamedBufferRange(u32 n, i64 at, i64 size, u32 how) { (void)size; (void)how; CycuBuf* b = cycu_buf(n); return b->host ? (u8*)b->host + at : NULL; }
static void CYGL_API cycu_DeleteBuffers(i32 n, const u32* names) {
  for (i32 i = 0; i < n; i++) if (names[i] && names[i] < cycu.bufs) {
    cycu_release(cycu_buf(names[i])); /* loops that use it still come before all that uses its memory next */
    if (cycu.free_bufs >= cycu.free_cap) {
      const u32 cap = cycu.free_cap ? cycu.free_cap * 2 : 256;
      u32* f = realloc(cycu.free_buf, cap * sizeof *f);
      if (!f) continue;
      cycu.free_buf = f;
      cycu.free_cap = cap;
    }
    cycu.free_buf[cycu.free_bufs++] = names[i];
  }
}
/* Copies wait for the loops before them, and later loops for the copies: all of them are in one stream */
static void CYGL_API cycu_NamedBufferSubData(u32 n, i64 at, i64 size, const void* from) { if (size > 0) cycu_ok(cycu.cuMemcpyHtoD_v2(cycu_buf(n)->at + (u64)at, from, (size_t)size)); }
static void CYGL_API cycu_GetNamedBufferSubData(u32 n, i64 at, i64 size, void* to) { if (size > 0) cycu_ok(cycu.cuMemcpyDtoH_v2(to, cycu_buf(n)->at + (u64)at, (size_t)size)); }
static void CYGL_API cycu_CopyNamedBufferSubData(u32 from, u32 to, i64 a, i64 b, i64 size) { if (size > 0) cycu_ok(cycu.cuMemcpyDtoD_v2(cycu_buf(to)->at + (u64)b, cycu_buf(from)->at + (u64)a, (size_t)size)); }
static void CYGL_API cycu_ClearNamedBufferData(u32 n, u32 a, u32 b, u32 c, const void* v) { (void)a; (void)b; (void)c; u32 x = 0; if (v) memcpy(&x, v, 4); cycu_ok(cycu.cuMemsetD32_v2(cycu_buf(n)->at, x, (size_t)cycu_buf(n)->size / 4)); }
static void CYGL_API cycu_BindBufferRange(u32 target, u32 slot, u32 n, i64 at, i64 size) { (void)target; (void)size; if (slot < CYCU_SLOTS) { cycu.store[slot] = cycu_buf(n)->at + (u64)at; cycu.bound[slot] = n; } }

static void CYGL_API cycu_UseProgram(u32 p) { cycu.now = p; }
static void CYGL_API cycu_ProgramUniform1uiv(u32 p, i32 at, i32 n, const u32* w) {
  if (!p || p > cycu.programs) return;
  CycuProgram* q = &cycu.program[p - 1];
  if (at >= 0 && at + n <= q->words) memcpy(q->w + at, w, (size_t)n * 4);
}
static CY_COLD u32 cycu_translate(const char* text, i32 first, i32 params, i32 words, const u32 block[3]);

/* ---- several rounds in one start

   step(a, b); step(b, a); step(a, b) ...: every round writes one array completely and reads only the other one, so the numbers between are seen by nobody but the
   next round. The compiler knows such loops and has texts that make several rounds at once (gpu/steps.rs). A start of such a loop is held back here. The next one
   with the same numbers and the arrays exchanged is counted. When there are more than the largest text makes, that text runs; everything else that has to do
   with the card first runs what is still held back. The last round always runs alone: so both arrays hold what they would hold without all this.
   These texts are only right for small cells (0 and 1, for example). That is not tested by looking: the ordinary loop gives such cells whatever it reads, and
   `small` of a buffer remembers that until somebody else writes there. */
CY_ONE struct {
  bool off;                                                             /* CYPRA_PTX_STEPS=off */
  CygSteps* offer; u32 offer_from, offer_to; i64 offer_h, offer_w;      /* what the next start is */
  /* what is held back: n rounds, the first of them reads `from` */
  i32 n, most;
  u32 program;
  CygSteps* steps;
  u32 from, to;
  u64 at_from, at_to, at_err;
  i64 h, w;
  u32 grid[3], words[800 /* as cygc.words */];
  struct CygOwn* own;                                                   /* starts over own elements instead, or the last start was one: see gpuown.h */
  i32 busy;                                                             /* another thread may want numbers from the card, see cycu_fetch */
} cycu_held;
static void cycu_enter(void) {
  while (__atomic_exchange_n(&cycu_held.busy, 1, __ATOMIC_ACQUIRE)) {
#ifdef _WIN32
    Sleep(0);
#else
    usleep(1);
#endif
  }
}
static void cycu_leave(void) { __atomic_store_n(&cycu_held.busy, 0, __ATOMIC_RELEASE); }
CY_INLINE bool cycu_holds(void) { return cycu.on && __atomic_load_n(&cycu_held.n, __ATOMIC_RELAXED) > 0; }

static void cycu_run_held(bool more);
#include "gpuown.h"

/* Does this text fit the array? */
static bool cycu_suits(const CygStepsText* t, i64 h, i64 w) {
  return t->gl >= 0 && !(w % 16) && w >= t->cols && h >= t->edge && ((w + t->cols - 1) / t->cols * ((h + t->rows - 1) / t->rows) + t->threads - 1) / t->threads < 65536;
}
/* Runs what is held back; more: only as long as there is more than the largest text makes, because the program goes on with it */
static void cycu_run_held(bool more) {
  if (cycu_held.own) { cycu_run_own(); return; }
  while (cycu_held.n > (more ? cycu_held.most : 0)) {
    const CygStepsText* t = NULL;
    for (i32 i = 0; i < cycu_held.steps->texts && !t; i++) {
      const CygStepsText* x = &cycu_held.steps->text[i];
      if (x->rounds < cycu_held.n && x->gl > 0 && cycu_suits(x, cycu_held.h, cycu_held.w)) t = x;
    }
    if (t) {
      const CycuProgram* q = &cycu.program[t->gl - 1];
      const i64 threads = (cycu_held.w + t->cols - 1) / t->cols * ((cycu_held.h + t->rows - 1) / t->rows);
      u32 w[4] = { 0, (u32)cycu_held.h, 0, (u32)cycu_held.w };
      void* a[] = { w, &cycu_held.at_from, &cycu_held.at_to };
      cycu_ok(cycu.cuLaunchKernel(q->f, (u32)((threads + t->threads - 1) / t->threads), 1, 1, (u32)t->threads, 1, 1, 0, NULL, a, NULL));
    } else {
      const CycuProgram* q = &cycu.program[cycu_held.program - 1];
      const bool ahead = cycu_held.steps->from < cycu_held.steps->to;
      void* a[] = { cycu_held.words, ahead ? &cycu_held.at_from : &cycu_held.at_to, ahead ? &cycu_held.at_to : &cycu_held.at_from, &cycu_held.at_err };
      cycu_ok(cycu.cuLaunchKernel(q->f, cycu_held.grid[0], cycu_held.grid[1], cycu_held.grid[2], q->block[0], q->block[1], q->block[2], 0, NULL, a, NULL));
    }
    /* the number of rounds was odd: the newest numbers are in the other array now */
    const u32 n = cycu_held.from; cycu_held.from = cycu_held.to; cycu_held.to = n;
    const u64 at = cycu_held.at_from; cycu_held.at_from = cycu_held.at_to; cycu_held.at_to = at;
    __atomic_store_n(&cycu_held.n, cycu_held.n - (t ? t->rounds : 1), __ATOMIC_RELAXED);
  }
}
/* In front of everything that reads, writes, copies, clears, frees, waits, or measures time */
static void cycu_first(void) { cycu_enter(); cycu_run_held(false); cycu_own_end(); cycu_own.needs++; cycu_leave(); }

/* Some loops give small cells only when they have read small ones. The processor has just sent these numbers, so it can look; larger ones are soon found */
static void cycu_look(u32 n, const u8* x, i64 bytes) {
  CycuBuf* b = cycu_buf(n);
  if (b->small || b->host) return;
  u8 all = 0;
  for (i64 i = 0; i < bytes && all < 4; ) {
    const i64 end = bytes - i > 4096 ? i + 4096 : bytes;
    for (; i < end; i++) all |= x[i];
  }
  if (all < 4) b->small = all < 2 ? all + 1 : 4;
}
static bool cycu_is_small(const CygSteps* s, u32 n) { const CycuBuf* b = cycu_buf(n); return b->small && b->small <= s->top + 1; }
/* A loop has written all of this array; from_small: after it has read small cells */
static void cycu_written(const CygSteps* s, u32 n, bool from_small) { CycuBuf* b = cycu_buf(n); if (!b->host && (s->makes || from_small)) b->small = s->top + 1; }
static void cycu_offer(CygSteps* s, u32 from, u32 to, i64 h, i64 w) {
  cycu_held.offer = s;
  cycu_held.offer_from = from;
  cycu_held.offer_to = to;
  cycu_held.offer_h = h;
  cycu_held.offer_w = w;
}
/* The start of program cycu.now can wait; false: it has to run now */
static bool cycu_hold(CygSteps* s, u32 x, u32 y, u32 z) {
  const u32 from = cycu_held.offer_from, to = cycu_held.offer_to;
  const i64 h = cycu_held.offer_h, w = cycu_held.offer_w;
  const CycuProgram* q = &cycu.program[cycu.now - 1];
  if (cycu_held.own) { cycu_run_own(); cycu_own_end(); }
  const bool alone = cycu_alone(s);
  if (cycu_held.n) { /* the next round? Its newest numbers are where the last one has put them. The number of the start (10) says nothing to such a loop */
    const bool odd = cycu_held.n & 1;
    if (cycu_held.program == cycu.now && cycu_held.steps == s && from == (odd ? cycu_held.to : cycu_held.from) && to == (odd ? cycu_held.from : cycu_held.to)
        && !memcmp(cycu_held.words, q->w, 10 * 4) && !memcmp(cycu_held.words + 11, q->w + 11, (size_t)(q->words - 11) * 4)) {
      __atomic_store_n(&cycu_held.n, cycu_held.n + 1, __ATOMIC_RELAXED);
      cycu_run_held(s->burst != s->expect);
      return true;
    }
    cycu_run_held(false);
  }
  if (alone) return false;
  CycuBuf *a = cycu_buf(from), *b = cycu_buf(to);
  if (cycu_held.off || !cycu_is_small(s, from) || a->host || b->host || q->params != 3 || q->words > 800 || q->words < 12 || from == to) return false;
  if ((a->at | b->at) & 15 || a->size < h * w || b->size < h * w) return false;
  /* the driver needs some tenths of a second for a text, once: not for a program that is soon done */
  s->cells += (f64)h * (f64)w;
  if (!cyg.always && s->cells < 0x1p28) return false;
  i32 most = 0;
  for (i32 i = 0; i < s->texts; i++) {
    CygStepsText* t = &s->text[i];
    if (!t->gl && cycu_suits(t, h, w)) {
      const u32 block[3] = { (u32)t->threads, 1, 1 }, p = cycu_translate(t->ptx, 0, 2, 4, block);
      t->gl = p ? (i32)p : -1;
    }
    if (t->gl > 0 && cycu_suits(t, h, w) && t->rounds > most) most = t->rounds;
  }
  if (!most) return false;
  q = &cycu.program[cycu.now - 1]; /* (the list may have moved) */
  cycu_held.most = most;
  cycu_held.program = cycu.now;
  cycu_held.steps = s;
  cycu_held.from = from;
  cycu_held.to = to;
  cycu_held.at_from = cycu.store[q->first + s->from];
  cycu_held.at_to = cycu.store[q->first + s->to];
  cycu_held.at_err = cycu.store[q->first + 2];
  cycu_held.h = h;
  cycu_held.w = w;
  cycu_held.grid[0] = x; cycu_held.grid[1] = y; cycu_held.grid[2] = z;
  memcpy(cycu_held.words, q->w, (size_t)q->words * 4);
  __atomic_store_n(&cycu_held.n, 1, __ATOMIC_RELAXED);
  return true;
}

static void CYGL_API cycu_DispatchCompute(u32 x, u32 y, u32 z) {
  CygSteps* s = cycu_held.offer;
  cycu_held.offer = NULL;
  if (!cycu.now || cycu.now > cycu.programs) return;
  cycu_enter();
  if (!(s ? cycu_hold(s, x, y, z) : cycu_hold_own(x, y, z))) {
    cycu_run_held(false);
    CycuProgram* q = &cycu.program[cycu.now - 1];
    void* a[CYCU_SLOTS + 1];
    a[0] = q->w;
    for (i32 i = 0; i < q->params; i++) a[i + 1] = &cycu.store[q->first + i];
    cycu_ok(cycu.cuLaunchKernel(q->f, x, y, z, q->block[0], q->block[1], q->block[2], 0, NULL, a, NULL));
    for (i32 i = 0; i < q->params; i++) if (i >= 32 || !(q->reads >> i & 1)) cycu_buf(cycu.bound[q->first + i])->small = 0;
    if (cycu_held.own) cycu_own.last = cygc_now();
  }
  cycu_leave();
}
static void CYGL_API cycu_DeleteProgram(u32 p) {
  if (!p || p > cycu.programs || !cycu.program[p - 1].module) return;
  cycu.cuModuleUnload(cycu.program[p - 1].module);
  free(cycu.program[p - 1].w);
  cycu.program[p - 1] = (CycuProgram){ 0 };
}
static void CYGL_API cycu_MemoryBarrier(u32 what) { (void)what; }
static void CYGL_API cycu_Flush(void) {}
static void CYGL_API cycu_Finish(void) { cycu_ok(cycu.cuCtxSynchronize()); }

static void* cycu_event(void) {
  if (cycu.events) return cycu.event[--cycu.events];
  void* e = NULL;
  cycu_ok(cycu.cuEventCreate(&e, 0));
  return e;
}
static void* CYGL_API cycu_FenceSync(u32 a, u32 b) { (void)a; (void)b; void* e = cycu_event(); if (e) cycu_ok(cycu.cuEventRecord(e, NULL)); return e; }
static void CYGL_API cycu_DeleteSync(void* e) { if (!e) return; if (cycu.events < 128) cycu.event[cycu.events++] = e; else cycu.cuEventDestroy_v2(e); }
static u32 CYGL_API cycu_ClientWaitSync(void* e, u32 flags, u64 ns) {
  (void)flags;
  if (!e) return 0x911D;
  i32 r = cycu.cuEventQuery(e);
  if (!r) return 0x911A;
  if (r == 600 && ns) for (const i64 end = cygc_now() + (i64)ns; r == 600 && cygc_now() < end; ) {
#if defined(__x86_64__) || defined(__i386__)
    for (i32 i = 0; i < 8; i++) __builtin_ia32_pause();
#endif
    r = cycu.cuEventQuery(e);
  }
  if (r == 600) return 0x911B;
  return cycu_ok(r) ? 0x911C : 0x911D;
}
static u32 CYGL_API cycu_GetGraphicsResetStatus(void) { return cycu.lost ? 0x8255 : 0; }
/* Clocks come in pairs, 1 and 2, 3 and 4 ...: the first one shows a fixed time */
static void CYGL_API cycu_CreateQueries(u32 kind, i32 n, u32* out) {
  (void)kind;
  for (i32 i = 0; i < n; i++) { out[i] = 0; if (cycu.queries < 64 && cycu_ok(cycu.cuEventCreate(&cycu.query[cycu.queries], 0))) out[i] = ++cycu.queries; }
}
static void CYGL_API cycu_DeleteQueries(i32 n, const u32* q) { (void)n; (void)q; }
static void CYGL_API cycu_QueryCounter(u32 q, u32 kind) { (void)kind; if (q && q <= cycu.queries) cycu_ok(cycu.cuEventRecord(cycu.query[q - 1], NULL)); }
static void CYGL_API cycu_GetQueryObjectui64v(u32 q, u32 what, u64* out) {
  (void)what;
  *out = 1000;
  if (!q || q > cycu.queries || (q & 1)) return;
  f32 ms = 0;
  cycu_ok(cycu.cuEventSynchronize(cycu.query[q - 1]));
  if (cycu_ok(cycu.cuEventElapsedTime(&ms, cycu.query[q - 2], cycu.query[q - 1]))) *out = 1000 + (u64)((f64)ms * 1e6);
}

/* What the table `gl` gets: what is held back runs before all of these */
#define CYCU_AFTER(type, name, params, args) static type CYGL_API cycu_then_##name params { cycu_first(); return cycu_##name args; }
CYCU_AFTER(void, NamedBufferStorage, (u32 n, i64 size, const void* data, u32 flags), (n, size, data, flags))
CYCU_AFTER(void*, MapNamedBufferRange, (u32 n, i64 at, i64 size, u32 how), (n, at, size, how))
CYCU_AFTER(void, DeleteBuffers, (i32 n, const u32* names), (n, names))
CYCU_AFTER(void, GetNamedBufferSubData, (u32 n, i64 at, i64 size, void* to), (n, at, size, to))
CYCU_AFTER(void, DeleteProgram, (u32 p), (p))
CYCU_AFTER(void, Flush, (void), ())
CYCU_AFTER(void, Finish, (void), ())
CYCU_AFTER(void*, FenceSync, (u32 a, u32 b), (a, b))
CYCU_AFTER(void, QueryCounter, (u32 q, u32 kind), (q, kind))
static void CYGL_API cycu_then_NamedBufferSubData(u32 n, i64 at, i64 size, const void* from) { cycu_first(); cycu_buf(n)->small = 0; cycu_NamedBufferSubData(n, at, size, from); }
static void CYGL_API cycu_then_CopyNamedBufferSubData(u32 from, u32 to, i64 a, i64 b, i64 size) { cycu_first(); cycu_buf(to)->small = 0; cycu_CopyNamedBufferSubData(from, to, a, b, size); }
static void CYGL_API cycu_then_ClearNamedBufferData(u32 n, u32 a, u32 b, u32 c, const void* v) { cycu_first(); cycu_ClearNamedBufferData(n, a, b, c, v); cycu_buf(n)->small = !v && !(cycu_buf(n)->size & 3); /* all of it is 0 */ }

/* The driver translates the text for this card, and keeps the result in its own cache */
static CY_COLD u32 cycu_translate(const char* text, i32 first, i32 params, i32 words, const u32 block[3]) {
  CycuProgram* all = realloc(cycu.program, (cycu.programs + 1) * sizeof *all);
  if (!all) return 0;
  cycu.program = all;
  CycuProgram q = { .first = first, .params = params, .words = words, .block = { block[0], block[1], block[2] } };
  static char said[4000];
  said[0] = 0;
  i32 option[2] = { 5, 6 }; /* where errors are written, and how much room there is */
  void* value[2] = { said, (void*)(uintptr_t)sizeof said };
  const i32 r = cycu.cuModuleLoadDataEx(&q.module, text, 2, option, value);
  if (r) { cygl_say("CUDA error %d: %.3500s", r, said); return 0; }
  if (!cycu_ok(cycu.cuModuleGetFunction(&q.f, q.module, "main"))) return 0;
  /* the more registers a thread needs, the fewer threads fit into one unit of the card */
  i32 most = 0;
  if (!cycu_ok(cycu.cuFuncGetAttribute(&most, 0, q.f))) return 0;
  if ((u64)most < (u64)block[0] * block[1] * block[2]) { cygl_say("this card has room for %d threads of a block, not %u", most, block[0] * block[1] * block[2]); return 0; }
  if (!(q.w = calloc((size_t)words + 1, 4))) return 0;
  cycu.program[cycu.programs++] = q;
  return cycu.programs;
}

/* Is there a card of NVIDIA, and does its driver know CUDA? Then the table `gl` belongs to it from now on. */
static CY_COLD bool cycu_start(void) {
  const char* way = cy_getenv("CYPRA_GPU_WAY");
  if (CYG_DRAWS_TOO || cygl_last->used || (way && !strcmp(way, "opengl"))) return false;
#ifdef _WIN32
  HMODULE dll = LoadLibraryA("nvcuda.dll");
#define CYCU_GET(name, params) if (!(cycu.name = (void*)GetProcAddress(dll, #name))) return false;
#else
  void* dll = dlopen("libcuda.so.1", RTLD_NOW | RTLD_LOCAL);
#define CYCU_GET(name, params) if (!(cycu.name = (void*)dlsym(dll, #name))) return false;
#endif
  if (!dll) return false;
  CYCU_FUNCTIONS(CYCU_GET)
#undef CYCU_GET
  i32 n = 0, version = 0, best = -1, units = 0, clock = 0, integrated = 0;
  if (cycu.cuInit(0) || cycu.cuDeviceGetCount(&n) || n < 1) return false;
  for (i32 i = 0; i < n; i++) { /* the one with the most to offer */
    i32 d, u = 0;
    if (!cycu.cuDeviceGet(&d, i) && !cycu.cuDeviceGetAttribute(&u, 16, d) && u > units) { units = u; best = d; }
  }
  size_t memory = 0;
  if (best < 0 || cycu.cuDevicePrimaryCtxRetain(&cycu.context, best) || cycu.cuCtxSetCurrent(cycu.context) || cycu.cuDeviceTotalMem_v2(&memory, best)) return false;
  cycu.cuDeviceGetName(cycu.name, sizeof cycu.name, best);
  const char* piece = cy_getenv("CYPRA_CUDA_PIECE"); /* for measuring: how many bytes the L2 asks for at a time */
  if (piece) cycu.cuCtxSetLimit(5, (size_t)atoi(piece));
  cycu.cuDriverGetVersion(&version);
  cycu.cuDeviceGetAttribute(&clock, 13, best);
  cycu.units = units;
  /* What the work is cut for: never the name of a card, always what it says about itself (numbers of CUdevice_attribute). What a driver does not tell stays what every card has */
  i32 bus = 0, beat = 0;
  cycu.room = 49152; cycu.regs = 65536; cycu.threads = 1024; cycu.l2 = 2 << 20;
  cycu.cuDeviceGetAttribute(&cycu.room, 81, best); cycu.cuDeviceGetAttribute(&cycu.regs, 82, best); cycu.cuDeviceGetAttribute(&cycu.threads, 39, best);
  cycu.cuDeviceGetAttribute(&cycu.l2, 38, best); cycu.cuDeviceGetAttribute(&beat, 36, best); cycu.cuDeviceGetAttribute(&bus, 37, best); /* kHz, bits */
  cycu.cuDeviceGetAttribute(&integrated, 18, best);
  snprintf(cycu.version, sizeof cycu.version, "CUDA %d.%d", version / 1000, version / 10 % 100);
#define CYCU_PUT(name) gl.name = cycu_##name;
#define CYCU_THEN(name) gl.name = cycu_then_##name;
  CYCU_PUT(GetError) CYCU_PUT(GetString) CYCU_PUT(CreateBuffers) CYCU_THEN(NamedBufferStorage) CYCU_THEN(MapNamedBufferRange) CYCU_THEN(DeleteBuffers) CYCU_THEN(NamedBufferSubData)
  CYCU_THEN(GetNamedBufferSubData) CYCU_THEN(CopyNamedBufferSubData) CYCU_THEN(ClearNamedBufferData) CYCU_PUT(BindBufferRange) CYCU_PUT(UseProgram) CYCU_PUT(ProgramUniform1uiv)
  CYCU_PUT(DispatchCompute) CYCU_THEN(DeleteProgram) CYCU_PUT(MemoryBarrier) CYCU_THEN(Flush) CYCU_THEN(Finish) CYCU_THEN(FenceSync) CYCU_PUT(DeleteSync) CYCU_PUT(ClientWaitSync)
  CYCU_PUT(GetGraphicsResetStatus) CYCU_PUT(CreateQueries) CYCU_PUT(DeleteQueries) CYCU_THEN(QueryCounter) CYCU_PUT(GetQueryObjectui64v)
#undef CYCU_PUT
#undef CYCU_THEN
  const char* steps = cy_getenv("CYPRA_PTX_STEPS");
  cycu_held.off = steps && !strcmp(steps, "off");
  const char* own = cy_getenv("CYPRA_PTX_OWN");
  cycu_own.off = own && !strcmp(own, "off");
  cycu_own.patient = own && !strcmp(own, "patient");
  /* a context as the rest knows it */
  CyGlContext* x = cygl_last;
  x->used = x->current = true;
  x->own = x->gone = false;
  x->version = 460;
  x->thread = cygl_thread();
  x->serial = ++cygl_serial;
  x->group = ++cygl_groups;
  for (i32 i = 0; i < CYGL_STORES; i++) x->store[i].name = ~0u;
  cycu.on = true;
  cygc = (CygCard){ .blocks = CYCU_SLOTS - 4, .slots = CYCU_SLOTS, .block = (i64)memory, .words = 800, .threads = CYCU_GROUP, .map = true, .group = CYCU_GROUP, .poll = true, .wait = 2e-5,
    .reads_own = beat > 0 && bus > 0 ? (f64)beat * 1e3 * 2 * bus / 8 : 1e11, .reads_host = integrated ? 1e11 : 1e10, .rate = (f64)units * 64 * (f64)clock * 1e3, .measured = true };
  cygc.host = cygc_host_rate();
  return true;
}
/* One thread at a time brings numbers from the card into the memory of an array */
static void cycu_copies(bool begin) {
#ifdef _WIN32
  static SRWLOCK lock = SRWLOCK_INIT;
  if (begin) AcquireSRWLockExclusive(&lock); else ReleaseSRWLockExclusive(&lock);
#else
  if (begin) pthread_mutex_lock(&cycu_lock); else pthread_mutex_unlock(&cycu_lock);
#endif
}
/* Another thread needs numbers that are only on the card */
static CY_COLD void cycu_fetch(u32 name, i64 bytes, void* to, u64* wrote) {
  cycu_copies(true);
  bool ok = true;
  if (__atomic_load_n(wrote, __ATOMIC_ACQUIRE)) {
    ok = !cycu.cuCtxSetCurrent(cycu.context);
    if (ok) cycu_first(); /* the last loops may still be held back */
    cycu_enter();
    const u64 at = cycu_buf(name)->at;
    cycu_leave();
    ok = ok && !cycu.cuMemcpyDtoH_v2(to, at, (size_t)bytes);
    if (ok) __atomic_store_n(wrote, 0, __ATOMIC_RELEASE);
  }
  cycu_copies(false);
  if (!ok) cy_raise(CY_E_RUNTIME, NULL, "the graphics card has stopped");
}
#endif
