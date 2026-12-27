/* Loops that run on all cores by themselves: the parts of thread.c that cores.h declares. */
#include "cores.h"
void cys_sleep(f64 seconds);      /* os.c */

/* Nanoseconds. A loop is shared out when at least so much work is left. */
enum {
  PRICE_START = 1000000,         /* the threads have to be started */
  PRICE_WAKE = 150000,           /* they sleep */
  PRICE_READY = 40000,           /* they are looking out for work */
  PART_LEAST = 5000,             /* a part should not take less */
  LOOK_LEAST = 50000,            /* the first rounds say little about the others when they took less: they may have touched memory for the first time */
  RING = 256                     /* parts that are done or being done at a time */
};

#ifdef _WIN32
#include <malloc.h> /* _resetstkoflw */
#endif

typedef struct Member { CyHandler* chunk; u64 thread; u32 inside; } Member;
static struct {
  CyLoop* loop;
  void* ctx;                     /* a copy: the caller may leave its function while workers look at it */
  size_t ctx_cap;
  i64 n, base, size, chunks;     /* rounds from `base` on, in parts of `size` */
  i64 large, small;              /* number of parts of that size; those that follow are smaller */
  i64 given;                     /* rounds that the caller has got */
  bool probing, open, refused, over;
  bool fresh, dear;              /* `ns` was measured in this run; taking the results takes too long */
  f64 ns;                        /* time of a round on one core */
  i64 opened;                    /* when the workers were let in */
  i64 handed, busy;              /* when the caller got the last part; time that it has spent with parts, not waiting for them */
  CyHandler* handlers;           /* of the caller when it began: an exception that goes there leaves the loop */
  i64 begin;
  u64 count;                     /* loops that were shared out so far */
  Cond ready, room;
  Member* members;               /* threads that work on it */
  i64 team, seats;               /* workers at it; how many `members` has room for */
  CyPart* first;                 /* the part of the probe */
  CyPart* last;                  /* the one that the caller has got last: freed with the next call */
  _Alignas(64) i64 next;         /* first part that nobody has claimed */
  i64 joined;                    /* parts that the caller has got */
  _Alignas(64) i64 released;     /* and that it does not need any more */
  i64 failed;                    /* lowest part that failed */
  u32 stop, awaited;
  _Alignas(64) i64 spent;        /* time that all parts took */
  i64 done;                      /* and their rounds */
  struct { CyPart* part; u32 state; } ring[RING];
} job = { .ready = COND_INIT, .room = COND_INIT };
enum { WAITING, STARTED, DONE, FAILED };

/* ------------------------------------------------------------------ the load of the machine */

/* How many threads of this program would get a processor now, at most `threads`. When others keep the machine busy, sharing a loop does not make it faster:
   at its end the program waits for threads that do not run. */
#if defined(__linux__)
#include <fcntl.h>
#include <unistd.h>
static CY_COLD i64 look_at_load(i64 threads) {
  static int file = -2;
  char text[64];
  if (file == -2) file = open("/proc/loadavg", O_RDONLY | O_CLOEXEC);
  const ssize_t n = file >= 0 ? pread(file, text, sizeof text - 1, 0) : 0;
  if (n <= 0) return threads;
  text[n] = 0;
  int running;
  if (sscanf(text, "%*s %*s %*s %d/", &running) != 1) return threads; /* "0.50 0.40 0.30 3/512 12345": 3 threads want a processor at this moment */
  const i64 all = cys_cpu_count(true), mine = 1 + (PEEK(&pool.workers) ? PEEK(&pool.workers) - PEEK(&pool.asleep) : 0), others = running > mine ? running - mine : 0;
  /* nobody tells which processors the others use: when this program may use only some, they are taken to be spread over all */
  return threads - (others * threads + all / 2) / (all > 0 ? all : 1);
}
#elif defined(_WIN32)
static u64 ticks_of(const FILETIME* t) { return (u64)t->dwHighDateTime << 32 | t->dwLowDateTime; }
typedef struct Busy { u64 idle, all, own; } Busy;
static bool busy_now(Busy* b) {
  FILETIME idle, kernel, user, x, y;
  if (!GetSystemTimes(&idle, &kernel, &user)) return false;
  *b = (Busy){ ticks_of(&idle), ticks_of(&kernel) + ticks_of(&user), 0 }; /* the time of the kernel contains the idle time */
  if (GetProcessTimes(GetCurrentProcess(), &x, &y, &kernel, &user)) b->own = ticks_of(&kernel) + ticks_of(&user);
  return true;
}
static Busy busy_before;
__attribute__((constructor)) static void busy_start(void) { busy_now(&busy_before); }
static CY_COLD i64 look_at_load(i64 threads) {
  static f64 others; /* part of the machine that other programs use; the clocks are too coarse for less than some hundredths of a second */
  const i64 all = cys_cpu_count(true);
  Busy b;
  if (busy_now(&b) && b.all - busy_before.all > (u64)all * 500000) {
    const f64 time = (f64)(b.all - busy_before.all);
    others = 1 - ((f64)(b.idle - busy_before.idle) + (f64)(b.own - busy_before.own)) / time;
    if (others < 0) others = 0;
    busy_before = b;
  }
  return threads - (i64)(others * (f64)threads + 0.5);
}
#else
static i64 look_at_load(i64 threads) { return threads; }
#endif
static i64 eager(void);
static i64 free_cores(void) {
  static i64 known, until;
  static u32 looking;
  const i64 now = cys_time_ns(), threads = cy_cpu_count();
  if (eager()) return threads;
  if (now >= PEEK(&until) && !__atomic_exchange_n(&looking, 1, __ATOMIC_ACQUIRE)) {
    const i64 n = look_at_load(threads);
    __atomic_store_n(&known, n < 1 ? 1 : n, __ATOMIC_RELAXED);
    __atomic_store_n(&until, now + 20000000, __ATOMIC_RELAXED); /* 20 ms */
    __atomic_store_n(&looking, 0, __ATOMIC_RELEASE);
  }
  const i64 n = PEEK(&known);
  return n ? n : threads; /* another thread looks for the first time */
}

/* ------------------------------------------------------------------ parts */

typedef struct CyKept { struct CyKept* next; size_t used, cap; } CyKept; /* entries follow */
typedef struct KeptBytes { void* at; size_t n; } KeptBytes;                /* the bytes follow, up to a multiple of 16 */

void cy_keep(CyPart* p, void* at, size_t n) {
  const size_t need = sizeof(KeptBytes) + ((n + 15) & ~(size_t)15);
  CyKept* k = p->kept;
  if (!k || k->cap - k->used < need) {
    const size_t cap = need > 32 << 10 ? need : 32 << 10;
    CyKept* fresh = malloc(sizeof(CyKept) + 8 + cap);
    if (!fresh) fail_memory();
    *fresh = (CyKept){ k, 0, cap };
    __atomic_signal_fence(__ATOMIC_SEQ_CST);
    p->kept = k = fresh;
  }
  KeptBytes* e = (KeptBytes*)(void*)((char*)(k + 1) + 8 + k->used);
  e->at = at;
  e->n = n;
  memcpy(e + 1, at, n);
  __atomic_signal_fence(__ATOMIC_SEQ_CST); /* the thread may be torn out of here (share_close): only what is complete counts */
  k->used += need;
}
static void part_undo(CyPart* p) {
  for (const CyKept* k = p->kept; k; k = k->next)
    for (size_t i = 0; i < k->used;) {
      const KeptBytes* e = (const KeptBytes*)(const void*)((const char*)(k + 1) + 8 + i);
      memcpy(e->at, e + 1, e->n);
      i += sizeof(KeptBytes) + ((e->n + 15) & ~(size_t)15);
    }
}
static CyPart* part_new(i64 lo, i64 hi) {
  const CyLoop* l = job.loop;
  const size_t n = sizeof(CyPart) + l->head + (size_t)(hi - lo) * l->each;
  CyPart* p = calloc(1, n);
  for (int i = 0; !p && !(l->flags & CY_LOOP_STOPS); i++) { /* later parts cannot be undone: this one has to be done */
    if (i == 1000) { fputs("MemoryError: out of memory\n", stderr); exit(1); }
    cys_sleep(0.001);
    p = calloc(1, n);
  }
  if (p) { p->lo = lo; p->hi = hi; p->stop = &job.stop; }
  return p;
}
static void part_free(CyPart* p) {
  if (!p) return;
  const CyLoop* l = job.loop;
  for (u32 i = 0; i < l->grown; i++) {
    CyGrown* g = (CyGrown*)(void*)p->data + i;
    if (l->copied >> i & 1) parcel_free(g->data); else free(g->data);
  }
  if (l->nrefs) for (i64 r = 0; r < p->hi - p->lo; r++) for (u32 i = 0; i < l->nrefs; i++) {
    CyParcel* x;
    memcpy(&x, p->data + l->head + (size_t)r * l->each + l->refs[i], sizeof x);
    parcel_free(x);
  }
  for (CyKept *k = p->kept, *next; k; k = next) { next = k->next; free(k); }
  parcel_free(p->error);
  free(p);
}
void cy_part_list(CyPart* p, u32 k, const void* data, i64 n, size_t size) {
  CyGrown* g = (CyGrown*)(void*)p->data + k;
  if (n && !(g->data = malloc((size_t)n * size))) fail_memory();
  if (n) memcpy(g->data, data, (size_t)n * size);
  g->n = n;
}
void cy_part_parcel(CyPart* p, u32 k, const CyObj* list, i64 n) {
  CyGrown* g = (CyGrown*)(void*)p->data + k;
  if (n) g->data = cy_pack(list);
  g->n = n;
}

/* Runs a part. Whatever goes wrong comes back here: an exception, a stack that is full, and the news that nobody needs these rounds (see cy_tear() in gc.c).
   `me`: where the thread says that it is at work, NULL for the caller. */
static __attribute__((noinline)) bool part_run(CyPart* p, CyHandler** me) {
  CyHandler h = { .prev = cy_th.handlers, .frames = cy_th.frames, .show_depth = cy_th.show_depth };
  cy_th.handlers = &h;
  const int how = cy_setjmp(&h.jb);
  if (!how) {
    cy_th.chunk = &h;
    if (me) STORE(me, &h);
    job.loop->run(job.ctx, p);
  }
  cy_th.chunk = NULL;
  if (me) __atomic_store_n(me, NULL, __ATOMIC_SEQ_CST);
  if (how != 1) { /* cy_throw() has done this for an exception */
    cy_th.handlers = h.prev;
    cy_th.frames = h.frames;
    cy_th.show_depth = (i32)h.show_depth;
  }
  if (!how) return true;
  if (how == 2) {
    cy_heap_renew();
    cy_str_forget();
    return false;
  }
#ifdef _WIN32
  if (how == 3) _resetstkoflw();
#endif
  if (me) cy_regions_close(); /* those of the rounds that failed */
  /* without memory or stack the ordinary loop may still get along: it does not work on many rounds at the same time */
  if ((job.loop->flags & CY_LOOP_ENDS) && how == 1 && h.exc->h.tid != cy_exc_tid[CY_E_MEMORY]) p->error = pack_exc(h.exc);
  return false;
}

/* ------------------------------------------------------------------ workers */

static inline bool in_loop(void) { return cy_th.chunk || loop_heap(); }

static void set_state(i64 k, u32 state) {
  __atomic_store_n(&job.ring[k % RING].state, state, __ATOMIC_SEQ_CST);
  if (!__atomic_load_n(&job.awaited, __ATOMIC_SEQ_CST)) return;
  mutex_lock(&pool.lock);
  cond_signal(&job.ready);
  mutex_unlock(&pool.lock);
}
/* The caller waits until part k has got as far as `state`: a moment awake, then asleep. Returns less when no worker has come for it after a long time (the system
   may have refused to start any): then the ordinary loop has to go on, and nobody can take that part or a later one any more. */
static u32 await_state(i64 k, u32 state) {
  enum { ABSENT = 50 }; /* ms */
  u32 *at = &job.ring[k % RING].state, s;
  i64 begin = 0;
  for (u32 i = 0; (s = LOAD(at)) < state && wait_round(&i, &begin, LINGER_LEAST); ) {}
  if (s >= state) return s;
  mutex_lock(&pool.lock);
  __atomic_store_n(&job.awaited, 1, __ATOMIC_SEQ_CST);
  while ((s = __atomic_load_n(at, __ATOMIC_SEQ_CST)) < state) {
    i64 next = PEEK(&job.next);
    if (cond_wait(&job.ready, &pool.lock, next > k ? FOREVER : ABSENT) || next > k) continue;
    next = k;
    if (__atomic_compare_exchange_n(&job.next, &next, job.chunks, false, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED)) break;
  }
  __atomic_store_n(&job.awaited, 0, __ATOMIC_RELAXED);
  mutex_unlock(&pool.lock);
  return s;
}

/* Claims the next part that nobody has. NONE: there is none, or it is not needed. CROWDED: the caller has to take some results first; it must not wait for
   that itself, of course. */
enum { NONE = -1, CROWDED = -2 };
static i64 part_claim(void) {
  i64 k = PEEK(&job.next);
  do {
    if (LOAD(&job.stop) || k >= job.chunks || k > PEEK(&job.failed)) return NONE;
    if (k >= LOAD(&job.released) + RING) return CROWDED;
  } while (!__atomic_compare_exchange_n(&job.next, &k, k + 1, false, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED));
  return k;
}
/* A worker waits for the caller to take results: a moment awake, then asleep. */
static void wait_for_room(void) {
  const i64 seen = LOAD(&job.released);
  i64 begin = 0;
  for (u32 i = 0; LOAD(&job.released) == seen && !LOAD(&job.stop); )
    if (!wait_round(&i, &begin, 2 * PATIENT)) {
      mutex_lock(&pool.lock);
      if (LOAD(&job.released) == seen && !LOAD(&job.stop)) cond_wait(&job.room, &pool.lock, 1); /* nobody announces it: look again after a millisecond */
      mutex_unlock(&pool.lock);
    }
}

/* Does the next part. Anything but a number of a part: it was not done. */
static i64 part_next(CyHandler** me) {
  const i64 k = part_claim();
  if (k < 0) return k;
  /* Smaller parts at the end: nobody waits long for the last one, even when a slow processor does it. */
  const i64 lo = job.base + MIN(k, job.large) * job.size + (k > job.large ? (k - job.large) * job.small : 0), hi = MIN(lo + (k < job.large ? job.size : job.small), job.n), t = cys_time_ns();
  CyPart* p = part_new(lo, hi);
  job.ring[k % RING].part = p;
  if (p && job.loop->flags & CY_LOOP_STREAM) set_state(k, STARTED);
  const bool ok = p && part_run(p, me);
  __atomic_fetch_add(&job.spent, cys_time_ns() - t, __ATOMIC_RELAXED);
  __atomic_fetch_add(&job.done, hi - lo, __ATOMIC_RELAXED);
  if (!ok) {
    i64 f = PEEK(&job.failed);
    while (k < f && !__atomic_compare_exchange_n(&job.failed, &f, k, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) {}
  }
  set_state(k, ok ? DONE : FAILED);
  return k;
}
static void share_worker(void* ctx, i64 lo, i64 hi, i64 k) {
  (void)ctx; (void)lo; (void)hi;
  Member* m = &job.members[k];
  m->thread = cy_thread_id();
  STORE(&m->inside, 1);
  for (i64 did; (did = part_next(&m->chunk)) != NONE; ) if (did == CROWDED) wait_for_room();
  STORE(&m->inside, 0);
}
/* Waits for the workers. When the loop is over before its time, because of an exception or a `break`, some of them may be in the middle of rounds that the
   ordinary loop would never have got to: rounds that take an hour, or that do not end at all. After a short while they are torn out of them, wherever they
   are in the program. All that gets lost is private to the round, and what it has changed is undone. */
static void share_close(void) {
  enum { PATIENCE = 2000000 }; /* ns */
  u64 s = pool_shut();
  i64 begin = 0;
  for (u32 i = 0; INSIDE(s) && wait_round(&i, &begin, PATIENCE); ) s = LOAD(&pool.state);
  while (INSIDE(LOAD(&pool.state))) {
    for (i64 i = 0; i < job.team; i++) if (LOAD(&job.members[i].inside) && LOAD(&job.members[i].chunk)) cy_tear(job.members[i].thread, &job.members[i].chunk);
    mutex_lock(&pool.lock);
    __atomic_store_n(&pool.caller_asleep, 1, __ATOMIC_SEQ_CST);
    if (INSIDE(__atomic_load_n(&pool.state, __ATOMIC_SEQ_CST))) cond_wait(&pool.idle, &pool.lock, 1);
    __atomic_store_n(&pool.caller_asleep, 0, __ATOMIC_RELAXED);
    mutex_unlock(&pool.lock);
  }
}
/* Testing aid: with CY_SHARE=n in the environment every loop is shared out that can be, in parts of n rounds, or up to a thousand
   parts. The first runs of each loop, that is, and then some of them: otherwise a program with millions of short loops would take for ever. */
static i64 eager(void) {
  static i64 known;
  i64 n = PEEK(&known);
  if (!n) {
    const char* set = getenv("CY_SHARE");
    n = set && atoll(set) > 0 ? atoll(set) : -1;
    __atomic_store_n(&known, n, __ATOMIC_RELAXED);
  }
  return n > 0 ? n : 0;
}
static i64 price(void) { return eager() ? 0 : !PEEK(&pool.workers) ? PRICE_START : PEEK(&pool.asleep) ? PRICE_WAKE : PRICE_READY; }

static void share_open(f64 ns) {
  const CyLoop* l = job.loop;
  job.ns = ns;
  job.opened = cys_time_ns();
  job.busy = 0;
  const bool help = l->flags & CY_LOOP_HELP;
  const i64 threads = cy_cpu_count(), left = job.n - job.base;
  const f64 all = ns * (f64)left;
  i64 team = MIN(free_cores(), (i64)(all / (4 * PART_LEAST)) + 1);
  if (team < 2) team = 2;
  const i64 least = ns > 0 ? (i64)(PART_LEAST / ns) + 1 : 1;
  i64 size = left / (team * 12);
  if (size < least) size = least;
  if (size * team > left) size = left / team; /* everybody gets something */
  if (l->each && size > 1 << 16) size = 1 << 16;
  if (l->most && size > l->most) size = l->most;
  if (eager()) { size = MAX(eager(), left / 1000); team = threads; }
  job.size = size < 1 ? 1 : size;
  job.small = eager() ? job.size : MIN(job.size, MAX(job.size / 4, least));
  job.large = left * 3 / 4 / job.size;
  job.chunks = job.large + (left - job.large * job.size + job.small - 1) / job.small;
  __atomic_store_n(&job.count, job.count + 1, __ATOMIC_RELAXED); /* other threads of the program look at it */
  if (job.seats < team) {
    free(job.members);
    job.members = calloc((size_t)threads, sizeof(Member));
    job.seats = job.members ? threads : 0;
  }
  if (!job.members) { /* no memory for that: the ordinary loop goes on */
    job.over = true;
    return;
  }
  job.team = team - help;
  for (i64 i = 0; i < job.team; i++) job.members[i].inside = 0;
  job.open = true;
  /* With rounds of any length the caller only takes the results: it has to be there when something goes wrong in one part while another one goes on and on. */
  __atomic_store_n(&pool.linger, all / (f64)team > LINGER_MOST ? LINGER_MOST : (i64)(all / (f64)team) + PATIENT, __ATOMIC_RELAXED); /* no longer than the work took */
  pool_open(team, team - help, share_worker, NULL, threads, team - help);
}

/* ------------------------------------------------------------------ the caller */

static void never(CyLoop* l) {
  __atomic_store_n(&l->least, INT64_MAX >> 2, __ATOMIC_RELAXED);
  __atomic_store_n(&l->ask, INT64_MAX >> 2, __ATOMIC_RELAXED);
}
static bool paused(CyLoop* l) {
  if (CY_LIKELY(PEEK(&l->pause) <= 0)) return false;
  __atomic_fetch_sub(&l->pause, 1, __ATOMIC_RELAXED);
  return true;
}
i64 cy_loop_ask(CyLoop* l, CyWatch* w, i64 left) {
  w->hold = false;
  if (cy_cpu_count() == 1) { never(l); return -1; }
  if (in_loop() || PEEK(&pool.busy)) return -1;
  const i64 now = cys_time_ns();
  if (!w->begin) {
    if (left < 2 || paused(l)) return -1;
    *w = (CyWatch){ .begin = now, .left = left, .jobs = PEEK(&job.count), .hold = left >= 2 * cy_cpu_count() };
    const u32 t = __atomic_add_fetch(&l->tries, 1, __ATOMIC_RELAXED);
    if (t >= 8 && !eager()) __atomic_store_n(&l->ask, t >= 512 ? 256 : t >= 64 ? 64 : 8, __ATOMIC_RELAXED); /* usually short: look at long runs only */
    return 1;
  }
  if (w->jobs != PEEK(&job.count)) return -1; /* loops inside of this one do it */
  const i64 done = w->left - left;
  w->ns = (f64)(now - w->begin) / (f64)done;
  if (w->ns * (f64)left >= (f64)price()) {
    if (!w->sure && now - w->begin < LOOK_LEAST && left > 16 && !eager()) { /* some more, and without those */
      const i64 more = (i64)(LOOK_LEAST / (w->ns + 1)) + 1;
      w->sure = true;
      w->begin = now;
      w->left = left;
      w->hold = left >= 2 * cy_cpu_count();
      return more < left / 8 ? more : left / 8;
    }
    if (free_cores() < 2) return done; /* others need the processors: ask again later */
    if (!eager()) __atomic_store_n(&l->tries, 0, __ATOMIC_RELAXED);
    __atomic_store_n(&l->ask, 0, __ATOMIC_RELAXED);
    return 0;
  }
  if (left < 2) return -1;
  w->hold = w->left >= 2 * cy_cpu_count();
  return done; /* it may get slower: ask again when twice as much is done */
}

static void loop_leave(const CyHandler* to);
bool cy_loop_share(CyLoop* l, const void* ctx, i64 n, f64 ns) {
  if (in_loop() || n < 2 || (ns <= 0 && l->flags & CY_LOOP_STREAM)) return false;
  if (eager()) {
    const u32 k = __atomic_add_fetch(&l->tries, 1, __ATOMIC_RELAXED);
    if (k > 100 && k % 1009) return false;
  }
  if (cy_cpu_count() == 1) { never(l); return false; }
  if (ns <= 0 && paused(l)) return false;
  const bool fresh = ns > 0;
  if (!fresh) ns = (f64)PEEK(&l->ps) / 1000;
  if (ns > 0 && ns * (f64)n < (f64)price()) {
    __atomic_store_n(&l->least, (i64)(PRICE_READY / ns) + 1, __ATOMIC_RELAXED);
    return false;
  }
  if (eager()) __atomic_store_n(&l->least, 2, __ATOMIC_RELAXED);
  if (free_cores() < 2 || !pool_take()) return false;
  cy_loop_leave = loop_leave;
  cy_loop_stop = &job.stop;
  if (job.ctx_cap < l->ctx) {
    free(job.ctx);
    job.ctx = malloc(l->ctx);
    job.ctx_cap = job.ctx ? l->ctx : 0;
  }
  if (!job.ctx && l->ctx) { __atomic_store_n(&pool.busy, 0, __ATOMIC_RELEASE); return false; }
  if (l->ctx) memcpy(job.ctx, ctx, l->ctx);
  job.loop = l;
  job.n = n;
  job.base = job.next = job.joined = job.released = job.given = job.spent = job.done = 0;
  job.stop = job.awaited = 0;
  job.failed = INT64_MAX;
  job.open = job.refused = job.over = job.dear = false;
  job.fresh = fresh || ns <= 0; /* or will be */
  job.first = job.last = NULL;
  job.chunks = 0;
  job.handlers = cy_th.handlers;
  job.begin = cys_time_ns();
  for (u32 i = 0; i < RING; i++) { job.ring[i].part = NULL; job.ring[i].state = WAITING; }
  cy_th.sharing = true;
  job.probing = ns <= 0;
  if (!job.probing) share_open(ns);
  return true;
}

/* A part has failed. The program ends here when the loop allows it to, unless somebody catches the exception after all. */
static CyPart* give_up(CyPart* p) {
  job.over = true;
  if (p && p->error) {
    CyParcel* e = p->error;
    p->error = NULL;
    cy_throw((CyExc*)(void*)cy_unpack(e), NULL);
  }
  return NULL;
}
/* The first rounds of a loop that nobody has measured: this thread does them and looks at the clock. */
static CyPart* probe(void) {
  CyLoop* l = job.loop;
  i64 m = PEEK(&l->least) / 16;
  if (m > job.n / 4) m = job.n / 4;
  if (m < 1) m = 1;
  job.probing = false;
  const i64 begin = cys_time_ns();
  CyPart* p = job.first = part_new(0, m);
  set_loop_heap(cy_th.heap);
  const bool ok = p && part_run(p, NULL);
  set_loop_heap(NULL);
  if (!ok) return give_up(p);
  job.first = NULL;
  job.base = m;
  const f64 ns = (f64)(cys_time_ns() - begin + 1) / (f64)m;
  __atomic_store_n(&l->ps, (i64)(ns * 1000) + 1, __ATOMIC_RELAXED);
  if (ns * (f64)(job.n - m) >= (f64)price()) share_open(ns);
  else {
    __atomic_store_n(&l->least, (i64)(PRICE_READY / ns) + 1, __ATOMIC_RELAXED);
    job.over = true;
  }
  return p;
}

/* The caller has done something with a part and wants the next one. Whatever it does itself, the other cores cannot do meanwhile: when that is most of a round,
   as for rows of a big table that are copied as fast as they are made, the ordinary loop is as good. It can only take over when nothing is left of what
   later parts have written. */
static void look_at_costs(void) {
  if (!(job.loop->flags & CY_LOOP_STOPS) || !job.open || !job.last || job.last->lo < job.base || job.last->hi >= job.n) return;
  if (eager()) { job.dear = (job.count * 5 + (u64)job.joined) % 13 == 0; return; } /* anywhere, to test it */
  job.busy += cys_time_ns() - job.handed;
  /* the first rounds of a picture may be cheaper than the others: take what the workers have measured since */
  const i64 done = PEEK(&job.done), spent = PEEK(&job.spent);
  const f64 now = done > 0 ? (f64)spent / (f64)done : 0, each = now > job.ns ? now : job.ns;
  if (job.joined > 3 && job.busy > 5 * PART_LEAST && (f64)job.busy > 0.75 * each * (f64)(job.last->hi - job.base)) job.dear = true;
}
static CyPart* part_get(void);
CyPart* cy_loop_part(void) {
  look_at_costs();
  CyPart* p = part_get();
  job.handed = cys_time_ns();
  return p;
}
static CyPart* part_get(void) {
  const bool stream = job.loop->flags & CY_LOOP_STREAM;
  if (stream && job.last && !job.over) {
    const i64 k = job.joined - 1;
    job.given = job.last->hi;
    await_state(k, DONE); /* its worker has done the last round, but may not have left it yet */
    job.ring[k % RING].part = NULL;
    job.ring[k % RING].state = WAITING;
    STORE(&job.released, k + 1);
  }
  job.over |= job.dear;
  if (job.over && stream) return NULL; /* cy_loop_end() looks after the last part */
  part_free(job.last);
  job.last = job.first = NULL;
  if (job.over) return NULL;
  if (job.probing) {
    CyPart* p = probe();
    if (p) job.given = p->hi;
    return job.last = p;
  }
  const i64 k = job.joined;
  if (k >= job.chunks) return NULL;
  if (job.loop->flags & CY_LOOP_HELP) {
    set_loop_heap(cy_th.heap);
    while (!LOAD(&job.ring[k % RING].state) && part_next(NULL) >= 0) {}
    set_loop_heap(NULL);
  }
  const u32 state = await_state(k, stream ? STARTED : DONE);
  if (state == WAITING) return give_up(NULL);
  CyPart* p = job.ring[k % RING].part;
  if (stream ? !p : state == FAILED) return give_up(p);
  job.joined = k + 1;
  if (!stream) {
    job.ring[k % RING].part = NULL;
    job.ring[k % RING].state = WAITING;
    STORE(&job.released, k + 1);
    job.given = p->hi;
  }
  return job.last = p;
}
static bool round_wait(CyPart* p, i64 i) {
  const u32* state = &job.ring[(job.joined - 1) % RING].state;
  i64 begin = 0;
  for (u32 r = 0;;) {
    const bool failed = LOAD(state) == FAILED; /* first: the last rounds before the failure count */
    if (LOAD(&p->ready) > i) return true;
    if (failed) break;
    if (wait_round(&r, &begin, LINGER_LEAST)) continue;
    mutex_lock(&pool.lock);
    __atomic_store_n(&job.awaited, 1, __ATOMIC_SEQ_CST);
    cond_wait(&job.ready, &pool.lock, 1); /* nobody announces single rounds: look again after a millisecond */
    __atomic_store_n(&job.awaited, 0, __ATOMIC_RELAXED);
    mutex_unlock(&pool.lock);
  }
  job.given = p->lo + i;
  job.over = true;
  return false;
}
bool cy_loop_round_slow(CyPart* p, i64 i) {
  const i64 t = cys_time_ns();
  const bool there = round_wait(p, i);
  job.busy -= cys_time_ns() - t;
  return there;
}
void cy_loop_refuse(void) {
  job.given = job.last->lo;
  job.refused = job.over = true;
}

/* Was it worth it? The machine may have other things to do: then the caller has waited for threads that did not get a core. */
static void verdict(void) {
  CyLoop* l = job.loop;
  if (!job.open || eager() || (!job.dear && job.given < job.n)) return;
  const f64 alone = job.ns * (f64)(job.given - job.base), took = (f64)(cys_time_ns() - job.opened);
  if (!job.dear && took < 0.9 * alone) { __atomic_store_n(&l->rest, 0, __ATOMIC_RELAXED); return; }
  if (job.fresh) {
    const i64 rest = PEEK(&l->rest) * 2, now = rest < 16 ? 16 : rest > 4096 ? 4096 : rest;
    __atomic_store_n(&l->rest, now, __ATOMIC_RELAXED);
    __atomic_store_n(&l->pause, now, __ATOMIC_RELAXED);
  }
  job.done = 0; /* the next run measures the rounds anew */
  __atomic_store_n(&l->ps, 0, __ATOMIC_RELAXED);
}
i64 cy_loop_end(void) {
  cy_th.sharing = false;
  STORE(&job.stop, 1);
  if (job.open) share_close();
  verdict();
  if (job.refused) part_undo(job.last);
  if (job.first && job.first != job.last) { part_undo(job.first); part_free(job.first); }
  for (u32 i = 0; i < RING; i++) if (job.ring[i].part) {
    if (job.ring[i].part == job.last) job.last = NULL;
    part_undo(job.ring[i].part);
    part_free(job.ring[i].part);
    job.ring[i].part = NULL;
  }
  part_free(job.last);
  job.last = job.first = NULL;
  if (job.done > 0) __atomic_store_n(&job.loop->ps, (i64)((f64)job.spent * 1000 / (f64)job.done) + 1, __ATOMIC_RELAXED);
  const i64 given = job.given;
  __atomic_store_n(&pool.linger, LINGER_MOST, __ATOMIC_RELAXED);
  __atomic_store_n(&pool.busy, 0, __ATOMIC_RELEASE);
  return given;
}
/* An exception goes to `to`: does it leave the loop that this thread shares out? */
static void loop_leave(const CyHandler* to) {
  if (cy_th.chunk || to != job.handlers) return;
  cy_loop_end();
}

/* ------------------------------------------------------------------ tests */

/* Pointers in the order in which their objects were made mostly go up: runs of rising addresses, few of them. */
typedef struct Run { uintptr_t lo, hi; } Run;
enum { RUNS = 64 };
static i64 runs_of(void* const* a, i64 n, Run* r) { /* 0: too many */
  i64 m = 0;
  for (i64 i = 0; i < n;) {
    if (m == RUNS) return 0;
    const i64 from = i;
    while (++i < n && (uintptr_t)a[i] > (uintptr_t)a[i - 1]) {}
    r[m++] = (Run){ (uintptr_t)a[from], (uintptr_t)a[i - 1] };
  }
  return m;
}
static bool runs_apart(const Run* a, i64 n, const Run* b, i64 m) {
  for (i64 i = 0; i < n; i++)
    for (i64 k = a == b ? i + 1 : 0; k < m; k++) if (a[i].lo <= b[k].hi && b[k].lo <= a[i].hi) return false;
  return true;
}
static bool all_new(void* const* a, i64 n, void* const* b, i64 m) { /* with a table: is a without repetition, and nothing of b in it? */
  size_t cap = 16;
  while (cap < (size_t)n * 2) cap *= 2;
  void** t = calloc(cap, sizeof *t);
  if (!t) return false;
  bool ok = true;
  for (i64 i = 0; i < n && ok; i++) {
    size_t k = ((uintptr_t)a[i] >> 4) * 0x9E3779B97F4A7C15ull >> 20 & (cap - 1);
    while (t[k] && t[k] != a[i]) k = (k + 1) & (cap - 1);
    ok = !t[k];
    t[k] = a[i];
  }
  for (i64 i = 0; i < m && ok; i++) {
    size_t k = ((uintptr_t)b[i] >> 4) * 0x9E3779B97F4A7C15ull >> 20 & (cap - 1);
    while (t[k] && t[k] != b[i]) k = (k + 1) & (cap - 1);
    ok = !t[k];
  }
  free(t);
  return ok;
}
bool cy_different(void* const* a, i64 n) {
  Run r[RUNS];
  const i64 m = runs_of(a, n, r);
  return (m && runs_apart(r, m, r, m)) || all_new(a, n, NULL, 0);
}
bool cy_disjoint(void* const* a, i64 n, void* const* b, i64 m) {
  Run r[RUNS], s[RUNS];
  const i64 x = runs_of(a, n, r), y = runs_of(b, m, s);
  if (!n || !m || (x && y && runs_apart(r, x, s, y))) return true;
  /* the table must not hold anything twice: put the elements of a in one after the other */
  size_t cap = 16;
  while (cap < (size_t)n * 2) cap *= 2;
  void** t = calloc(cap, sizeof *t);
  if (!t) return false;
  bool ok = true;
  for (i64 i = 0; i < n; i++) {
    size_t k = ((uintptr_t)a[i] >> 4) * 0x9E3779B97F4A7C15ull >> 20 & (cap - 1);
    while (t[k] && t[k] != a[i]) k = (k + 1) & (cap - 1);
    t[k] = a[i];
  }
  for (i64 i = 0; i < m && ok; i++) {
    size_t k = ((uintptr_t)b[i] >> 4) * 0x9E3779B97F4A7C15ull >> 20 & (cap - 1);
    while (t[k] && t[k] != b[i]) k = (k + 1) & (cap - 1);
    ok = !t[k];
  }
  free(t);
  return ok;
}
