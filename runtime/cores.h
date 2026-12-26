/* Loops that run on all cores by themselves (`cypra --cores`): what the generated code uses. The other half is cores_rt.h, a part of thread.c. CY_MT only.

   The compiler has proved that the rounds of such a loop do not need one another, see effects/cores.rs. Its code comes twice: as the ordinary loop, and as a
   function that does the *free part* of some rounds, a CyPart. The ordinary loop asks after a few rounds whether sharing the rest pays. If so, the threads of
   the pool work on parts, and the caller receives them in order: it joins sums and lists, or does what has to happen round after round. Whatever goes
   wrong in a part (an exception, a full stack, no memory, a sum that might not fit) ends the sharing at that place. What later rounds have written is
   undone, and the ordinary loop goes on from there: it does the same again, one round after the other, and raises what there is to raise. */
#ifndef CYPRA_CORES_H
#define CYPRA_CORES_H
#include "cypra.h"

typedef struct CyPart {
  i64 lo, hi;                    /* rounds lo .. hi - 1 */
  i64 ready;                     /* so many of them are done */
  const u32* stop;               /* not 0: nobody needs the rest */
  struct CyKept* kept;           /* what these rounds overwrite */
  CyParcel* error;
  _Alignas(16) char data[];      /* results: loop->head bytes, and loop->each bytes for every round; zero at first */
} CyPart;
/* A list that rounds append to: its new elements in malloc memory, or a parcel with a list of copies. At the start of the results. */
typedef struct CyGrown { void* data; i64 n; } CyGrown;

enum {
  CY_LOOP_ENDS = 1,              /* an exception ends the program: nobody sees what later rounds have done, and it can be raised as it is */
  CY_LOOP_HELP = 2,              /* the caller works on parts, too: all rounds take about the same time */
  CY_LOOP_STOPS = 8,             /* what later parts have written can be undone: the ordinary loop may take over at any part */
  CY_LOOP_STREAM = 4,            /* the caller gets every round as soon as it is done, see cy_loop_round() */
};
typedef struct CyLoop {
  void (*run)(void* ctx, CyPart* part);
  u32 ctx, head, each;           /* bytes */
  u32 flags;
  u32 grown, copied;             /* number of lists that grow; bits of those that are parcels */
  const u32* refs;               /* offsets of parcels in the results of a round */
  u32 nrefs;
  u32 most;                      /* rounds of a part at most */
  u32 tries;                     /* times that this loop was watched and found too short */
  i64 ask;                       /* rounds after which it asks for the first time */
  i64 least;                     /* a loop with short rounds: number of rounds that are worth a try */
  i64 ps;                        /* measured time of a round in picoseconds */
  i64 pause, rest;               /* sharing it was not faster: it stays alone for `pause` more runs, and had to do so for `rest` the last time */
} CyLoop;
/* One run of a loop */
typedef struct CyWatch { i64 begin, left; u64 jobs; f64 ns; bool sure; bool hold; /* loops inside of it have to wait for its decision */ } CyWatch;

/* `left` more rounds would follow. Returns 0 when they should be shared out, a number of rounds after which to ask again, or -1 for never. */
i64 cy_loop_ask(CyLoop* loop, CyWatch* w, i64 left);
/* Shares n rounds out. ns: time of a round, 0 when nobody knows. False: it does not pay, or is not possible now. After `true` the caller takes the parts
   with cy_loop_part() until it returns NULL, and calls cy_loop_end(). No other thread uses these functions meanwhile. */
bool cy_loop_share(CyLoop* loop, const void* ctx, i64 n, f64 ns);
CyPart* cy_loop_part(void);
/* Waits for round p->lo + i of the part that came last. False when it has failed: the ordinary loop begins with it. */
bool cy_loop_round_slow(CyPart* p, i64 i);
static inline CY_UNUSED bool cy_loop_round(CyPart* p, i64 i) { return i < p->hi - p->lo && (CY_LIKELY(__atomic_load_n(&p->ready, __ATOMIC_ACQUIRE) > i) || cy_loop_round_slow(p, i)); }
/* The part that came last cannot be joined. */
void cy_loop_refuse(void);
/* Ends the sharing. Returns the number of rounds that are done. */
i64 cy_loop_end(void);

/* For the free part of rounds */
#define CY_STOPPED(p) CY_UNLIKELY(__atomic_load_n((p)->stop, __ATOMIC_RELAXED))
#define CY_ROUND_DONE(p) __atomic_store_n(&(p)->ready, (p)->ready + 1, __ATOMIC_RELEASE)
void cy_keep(CyPart* p, void* at, size_t n);                     /* they are going to change these bytes */
void cy_part_list(CyPart* p, u32 k, const void* data, i64 n, size_t size);
void cy_part_parcel(CyPart* p, u32 k, const CyObj* list, i64 n);

/* Tests before the rounds are shared out */
bool cy_different(void* const* a, i64 n);                        /* no two of these pointers are the same */
bool cy_disjoint(void* const* a, i64 n, void* const* b, i64 m);  /* no pointer is in both */
static inline CY_UNUSED bool cy_absent(const void* x, void* const* a, i64 n) {
  bool hit = false;
  for (i64 i = 0; i < n; i++) hit |= a[i] == x;
  return !hit;
}
/* Smallest and largest value of a sum of up to 12 products of three numbers below 2^31 and a factor below 2^24 */
typedef struct CySpan { __int128 lo, hi; } CySpan;
#define CY_SPAN_MAX ((i64)1 << 31)
static inline CY_UNUSED CySpan cy_at(i64 v) { return (CySpan){ v, v }; }
static inline CY_UNUSED bool cy_small(i64 v) { return v > -CY_SPAN_MAX && v < CY_SPAN_MAX; }
static inline CY_UNUSED CySpan cy_plus(CySpan a, CySpan b) { return (CySpan){ a.lo + b.lo, a.hi + b.hi }; }
static inline CY_UNUSED CySpan cy_times(CySpan a, CySpan b) {
  const __int128 p = a.lo * b.lo, q = a.lo * b.hi, r = a.hi * b.lo, s = a.hi * b.hi, x = p < q ? p : q, y = r < s ? r : s, u = p > q ? p : q, v = r > s ? r : s;
  return (CySpan){ x < y ? x : y, u > v ? u : v };
}
static inline CY_UNUSED CySpan cy_union(CySpan a, CySpan b) { return (CySpan){ a.lo < b.lo ? a.lo : b.lo, a.hi > b.hi ? a.hi : b.hi }; }
/* A counter that takes up to n.hi values from 0 on */
static inline CY_UNUSED CySpan cy_counter(CySpan n, bool* ok) {
  if (n.hi > CY_SPAN_MAX) *ok = false;
  return (CySpan){ 0, n.hi > CY_SPAN_MAX ? CY_SPAN_MAX : n.hi > 1 ? n.hi - 1 : 0 };
}
/* Places stride * round + rest in a list, for the rounds from 0 on: numbers that fit once cy_places() has said so */
typedef struct CyPlaces { i64 stride, lo, hi; } CyPlaces;
/* Does every round have places of its own, all of them in the list? Does `o` lie outside of all? */
static inline CY_UNUSED bool cy_places(CyPlaces* p, CySpan stride, CySpan rest, i64 n, i64 len) {
  const __int128 s = stride.lo, w = s < 0 ? -s : s, end = s * (n - 1);
  if (stride.lo != stride.hi || w <= rest.hi - rest.lo) return false;
  if (rest.lo + (end < 0 ? end : 0) < 0 || rest.hi + (end > 0 ? end : 0) >= len) return false;
  *p = (CyPlaces){ (i64)s, (i64)rest.lo, (i64)rest.hi };
  return true;
}
static inline CY_UNUSED i64 cy_first(const CyPlaces* p, i64 lo, i64 hi) { return p->lo + p->stride * (p->stride < 0 ? hi - 1 : lo); }
static inline CY_UNUSED i64 cy_last(const CyPlaces* p, i64 lo, i64 hi) { return p->hi + p->stride * (p->stride < 0 ? lo : hi - 1); }
static inline CY_UNUSED bool cy_outside(const CyPlaces* p, i64 n, CySpan o) { return o.lo >= 0 && (o.hi < cy_first(p, 0, n) || o.lo > cy_last(p, 0, n)); }
#endif
