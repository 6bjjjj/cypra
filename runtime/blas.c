/* Matrix products. The compiler replaces loop nests of the form

     for r: for k: for c:  x[r][c] += a[r][k] * y[k][c]            (in any order of r and k)

   by cy_gemm_*, once it has checked that all elements exist and that x does not overlap a or y. Each element of x receives the same
   additions in the same order as in the loops, without fused operations, so the result has the same bits; only the order in which different
   elements are finished changes. That allows to keep a tile of x in registers, to copy y so that it lies in the cache in one piece, and to
   use the widest vectors that the processor has, also in programs compiled for every processor.

   x[r][c] is x[r * xr + c], a[r][k] is a[r * ar + k * ak], y[k][c] is y[k * yk + c]. */
#include "cypra.h"
#include <stdlib.h>
#include <string.h>
#if defined(__x86_64__) && defined(__GNUC__) && !defined(CY_NO_WIDE)
#include <immintrin.h>
#endif

#if defined(__x86_64__) && defined(__GNUC__) && !defined(CY_NO_WIDE)
#define DISPATCH 1
#ifdef __clang__ /* leaves out the whole attribute when it does not know a word in it; the vectors in here have their size anyway */
#define T512 __attribute__((target("avx512f,avx512vl,avx512dq,avx512bw")))
#else
#define T512 __attribute__((target("avx512f,avx512vl,avx512dq,avx512bw,prefer-vector-width=512")))
#endif
#define T256 __attribute__((target("avx2")))
#else
#define DISPATCH 0
#endif

enum {
  KC = 256,          /* rows of y that are used at once */
  RC = 96,           /* rows of x in a tile */
  NARROW = 64,       /* columns of a tile for which a is not copied */
  ALIGN = 64,
  SMALL = 40000,     /* bytes: up to this size y is read where it is */
  WAIT = 4000        /* how often to look whether another thread has finished a copy before making one of one's own */
};
#define TILE 1e5                  /* multiplications in a tile, at least */
#define COPY_MOST ((i64)64 << 20) /* bytes of the copy of y; if that is not enough, the columns are done in several turns */

/* A product that is divided into tiles of x. Each tile is finished by one thread, so tiles need not wait for one another. */
typedef struct Job {
  void* x;
  const void *a, *y;
  i64 xr, ar, ak, yk, rows, inner, cols;
  i64 down, across;       /* tiles below one another and side by side */
  void* copy;             /* of y: panels of W columns, one after the other */
  i64 parts;              /* parts of a panel, KC rows each */
  u8* state;              /* of each part of each panel */
} Job;
typedef struct Kernel {
  i64 size, w;
  void (*direct)(const Job* j);
  void (*tiles)(void* job, i64 lo, i64 hi, i64 chunk);
} Kernel;

/* The copy of y is made by whoever needs a part of it first. */
enum { MISSING, MAKING, DONE };
enum { USE, MAKE, OWN };
static inline int ask(u8* state) {
  u8 s = __atomic_load_n(state, __ATOMIC_ACQUIRE);
  if (s == DONE) return USE;
  if (s == MISSING && __atomic_compare_exchange_n(state, &s, MAKING, false, __ATOMIC_ACQUIRE, __ATOMIC_ACQUIRE)) return MAKE;
  for (int i = 0; i < WAIT; i++) {
    if (__atomic_load_n(state, __ATOMIC_ACQUIRE) == DONE) return USE;
#if defined(__x86_64__)
    __builtin_ia32_pause();
#endif
  }
  return OWN; /* the other thread may have lost its core */
}

#define NAME plain_f32
#define E f32
#define S ps
#define B 16
#define V 2
#define MR 4
#define TARGET 
#define MASKS 0
#include "gemm.h"
#define NAME plain_f64
#define E f64
#define S pd
#define B 16
#define V 2
#define MR 4
#define TARGET 
#define MASKS 0
#include "gemm.h"
#if DISPATCH
static const u32 ones_zeros[16] = { ~0u, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u };
#define NAME wide_f32
#define E f32
#define S ps
#define B 64
#define V 3
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME slim_f32
#define E f32
#define S ps
#define B 32
#define V 1
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME half_f32
#define E f32
#define S ps
#define B 32
#define V 2
#define MR 6
#define TARGET T256
#define MASKS 1
#include "gemm.h"
#define NAME wide_f64
#define E f64
#define S pd
#define B 64
#define V 3
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME slim_f64
#define E f64
#define S pd
#define B 32
#define V 1
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME half_f64
#define E f64
#define S pd
#define B 32
#define V 2
#define MR 6
#define TARGET T256
#define MASKS 1
#include "gemm.h"

/* The same with fused operations, for products that a library function defines: a * b + c is rounded once, not twice. That is a little more
   exact and up to a quarter faster, but the last bits differ from those of the loops, and from processor to processor. */
#ifdef __clang__
#pragma clang fp contract(fast)
#else
#pragma GCC push_options
#pragma GCC optimize("fp-contract=fast")
#endif
#define F256 __attribute__((target("avx2,fma")))
#define NAME fused_wide_f32
#define E f32
#define S ps
#define B 64
#define V 3
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME fused_slim_f32
#define E f32
#define S ps
#define B 32
#define V 1
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME fused_half_f32
#define E f32
#define S ps
#define B 32
#define V 2
#define MR 6
#define TARGET F256
#define MASKS 1
#include "gemm.h"
#define NAME fused_wide_f64
#define E f64
#define S pd
#define B 64
#define V 3
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME fused_slim_f64
#define E f64
#define S pd
#define B 32
#define V 1
#define MR 8
#define TARGET T512
#define MASKS 2
#include "gemm.h"
#define NAME fused_half_f64
#define E f64
#define S pd
#define B 32
#define V 2
#define MR 6
#define TARGET F256
#define MASKS 1
#include "gemm.h"
#ifdef __clang__
#pragma clang fp contract(off)
#else
#pragma GCC pop_options
#endif
#endif

/* 0 every processor, 1 AVX2 with FMA, 2 AVX-512 */
static int level(void) {
#if DISPATCH
  if (cy_cpu >= 4) return 2;
  if (cy_cpu >= 3 && __builtin_cpu_supports("fma")) return 1;
#endif
  return 0;
}

#if DISPATCH
/* Rows that fit into a short vector are faster in one */
#define KERNEL(E, l, cols) (l == 2 ? cols * (i64)sizeof(E) <= 32 ? &slim_##E : &wide_##E : l ? &half_##E : &plain_##E)
#define FUSED(E, l, cols) (l == 2 ? cols * (i64)sizeof(E) <= 32 ? &fused_slim_##E : &fused_wide_##E : l ? &fused_half_##E : &plain_##E)
#else
#define KERNEL(E, l, cols) ((void)l, &plain_##E)
#define FUSED KERNEL
#endif

/* The memory for the copy of the last product is kept for the next one: new pages are slow. */
typedef struct Room { i64 size; void* p; } Room;
static Room* spare;
static Room* room_take(i64 size) {
  Room* r = __atomic_exchange_n(&spare, NULL, __ATOMIC_ACQUIRE);
  if (r && r->size >= size) return r;
  free(r);
  r = malloc(sizeof *r + (size_t)size + ALIGN);
  if (!r) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  r->size = size;
  r->p = (void*)(((uintptr_t)(r + 1) + ALIGN - 1) & ~(uintptr_t)(ALIGN - 1));
  return r;
}
static void room_give(Room* r) { free(__atomic_exchange_n(&spare, r, __ATOMIC_ACQ_REL)); }

static void in_tiles(const Kernel* f, Job* j, i64 threads) {
  const i64 w = f->w, panels = (j->cols + w - 1) / w, bytes = panels * w * j->inner * f->size;
  j->parts = (j->inner + KC - 1) / KC;
  /* Enough tiles for all threads to finish at the same time, as long as a tile is worth the way to another core. A few equal cores finish
     together when their number divides that of the tiles. Wide tiles use the turned copy of a more often. */
  const f64 work = (f64)j->rows * (f64)j->inner * (f64)j->cols;
  j->down = (j->rows + RC - 1) / RC;
  j->across = 1;
  i64 n = j->down;
  for (; threads > 1 && work >= TILE * (f64)n; n = j->down * j->across) {
    const bool small = n >= 2 * threads && work < 3 * TILE * (f64)n;
    if (threads > 8 ? n >= 4 * threads : n >= 8 * threads || (n % threads == 0 && (n >= 4 * threads || small))) break;
    if (j->across < panels && j->cols * f->size * j->down >= 8 * j->rows * j->across) j->across++;
    else if (j->rows >= 32 * j->down) j->down++;
    else break;
  }
  Room* const r = room_take(bytes + panels * j->parts);
  j->copy = r->p;
  j->state = (u8*)r->p + bytes;
  memset(j->state, MISSING, (size_t)(panels * j->parts));
#ifdef CY_MT
  if (threads > 1) cy_parallel_for(n, f->tiles, j);
  else
#endif
  f->tiles(j, 0, n, 0);
  room_give(r);
}
/* Divides a product that is too big for one copy of y. One thread alone takes KC rows of y at a time, which stay in its cache; several
   threads take all rows, because they would have to wait for one another after each part. */
static __attribute__((noinline)) void in_turns(const Kernel* f, const Job* all, i64 threads) {
  const i64 deep = threads == 1 && all->inner > KC ? KC : all->inner;
  const i64 fit = COPY_MOST / f->size / deep / f->w * f->w, wide = fit > f->w ? fit : f->w;
  for (i64 c0 = 0; c0 < all->cols; c0 += wide) for (i64 k0 = 0; k0 < all->inner; k0 += deep) {
    Job j = *all;
    j.cols = all->cols - c0 < wide ? all->cols - c0 : wide;
    j.inner = all->inner - k0 < deep ? all->inner - k0 : deep;
    j.x = (char*)all->x + c0 * f->size;
    j.y = (const char*)all->y + (k0 * all->yk + c0) * f->size;
    j.a = (const char*)all->a + k0 * all->ak * f->size;
    in_tiles(f, &j, threads);
  }
}
static void product(const Kernel* f, const Job* j) {
  i64 threads = 1;
#ifdef CY_MT
  if (j->rows > 8 && (f64)j->rows * (f64)j->inner * (f64)j->cols >= 1e6) threads = cy_cpu_count();
#endif
  /* a copy pays only when y would leave the cache, and when it is used more than once or twice */
  if (j->rows <= 8 || (threads == 1 && j->yk > 0 && (f64)j->inner * (f64)j->yk * (f64)f->size <= SMALL)) f->direct(j);
  else in_turns(f, j, threads);
}
/* Are all places from + i * m + j * n with i < rows and j < cols inside of a list? */
static inline bool inside(i64 len, i64 from, i64 m, i64 rows, i64 n, i64 cols) {
  if (((u64)from | (u64)m | (u64)n | (u64)rows | (u64)cols) >> 31 == 0) return from + m * (rows - 1) + n * (cols - 1) < len;
  const __int128 a = (__int128)m * (rows - 1), b = (__int128)n * (cols - 1);
  return from + (a < 0 ? a : 0) + (b < 0 ? b : 0) >= 0 && from + (a > 0 ? a : 0) + (b > 0 ? b : 0) < len;
}
#define PRODUCT(E)                                                                                                               \
void cy_gemm_##E(E* x, i64 xr, const E* a, i64 ar, i64 ak, const E* y, i64 yk, i64 rows, i64 inner, i64 cols) {                   \
  if (rows <= 0 || inner <= 0 || cols <= 0) return;                                                                              \
  const int l = level();                                                                                                                         \
  const Job j = { .x = x, .a = a, .y = y, .xr = xr, .ar = ar, .ak = ak, .yk = yk, .rows = rows, .inner = inner, .cols = cols };  \
  product(KERNEL(E, l, cols), &j);                                                                                                     \
}                                                                                                                                \
void cy_gemm_lists_##E(E* x, i64 xn, i64 x0, i64 xr, const E* a, i64 an, i64 a0, i64 ar, i64 ak, const E* y, i64 yn, i64 y0, i64 yk, i64 rows, i64 inner, i64 cols) { \
  if (rows <= 0 || inner <= 0 || cols <= 0) return;                                                                              \
  if (!inside(xn, x0, xr, rows, 1, cols) || !inside(an, a0, ar, rows, ak, inner) || !inside(yn, y0, yk, inner, 1, cols)) cy_raise(CY_E_INDEX, NULL, "a matrix product leaves its lists"); \
  const int l = level();                                                                                                                         \
  const Job j = { .x = x + x0, .a = a + a0, .y = y + y0, .xr = xr, .ar = ar, .ak = ak, .yk = yk, .rows = rows, .inner = inner, .cols = cols }; \
  product(FUSED(E, l, cols), &j);                                                                                                      \
}
PRODUCT(f32)
PRODUCT(f64)

/* Matrices as lists of rows, rows r0 to r1 - 1 and so on:

     x[r][c] += a[r][k] * y[k][c],   starting from *first instead of x[r][c] when it is given

   with a[k][r] when `at` is set, and y[c][k] when `yt` is set. False, and nothing has changed, when a row is missing or too short, when a row
   of x occurs twice or belongs to a or y as well, or when memory is short: then the loops have to do the work. */
typedef struct __attribute__((may_alias)) AnyList { CY_LIST_FIELDS(void) } AnyList;
static const AnyList* row_of(const void* m, i64 i) { return ((const AnyList* const __attribute__((may_alias))*)((const AnyList*)m)->data)[i]; }
static bool rows_reach(const void* m, i64 r0, i64 r1, i64 cols) {
  if (CY_LEN((const AnyList*)m) < r1) return false;
  for (i64 r = r0; r < r1; r++) if (CY_LEN(row_of(m, r)) < cols) return false;
  return true;
}
/* Is no row of x used twice, or as a row of a or y? */
static bool rows_apart(const void* x, i64 r0, i64 r1, const void* a, i64 a0, i64 a1, const void* y, i64 y0, i64 y1) {
  size_t mask = 15;
  while (mask < 2 * (size_t)(r1 - r0)) mask = 2 * mask + 1;
  const AnyList** set = calloc(mask + 1, sizeof *set);
  bool ok = set != NULL;
#define SLOT(p) size_t i = ((uintptr_t)(p) >> 4) * 0x9E3779B97F4A7C15ull >> 20 & mask; while (set[i] && set[i] != (p)) i = (i + 1) & mask
  for (i64 r = r0; ok && r < r1; r++) { const AnyList* p = row_of(x, r); SLOT(p); ok = !set[i]; set[i] = p; }
  for (i64 r = a0; ok && r < a1; r++) { const AnyList* p = row_of(a, r); SLOT(p); ok = !set[i]; }
  for (i64 r = y0; ok && r < y1; r++) { const AnyList* p = row_of(y, r); SLOT(p); ok = !set[i]; }
#undef SLOT
  free(set);
  return ok;
}
#define ROWS(E)                                                                                                                  \
bool cy_gemm_rows_##E(void* x, i64 r0, i64 r1, i64 c0, i64 c1, const void* a, i64 k0, i64 k1, bool at, const void* y, bool yt, const E* first) { \
  const i64 rows = r1 - r0, inner = k1 - k0, cols = c1 - c0, a0 = at ? k0 : r0, a1 = at ? k1 : r1, y0 = yt ? c0 : k0, y1 = yt ? c1 : k1; \
  if (!rows_reach(x, r0, r1, c1) || !rows_reach(a, a0, a1, at ? r1 : k1) || !rows_reach(y, y0, y1, yt ? k1 : c1)) return false;  \
  if (!rows_apart(x, r0, r1, a, a0, a1, y, y0, y1)) return false;                                                                 \
  const f64 all = (f64)rows * (f64)cols + (f64)rows * (f64)inner + (f64)inner * (f64)cols;                                       \
  E* const fx = all < 1e11 ? malloc((size_t)all * sizeof(E)) : NULL;                                                             \
  if (!fx) return false;                                                                                                         \
  E *const fa = fx + rows * cols, *const fy = fa + rows * inner;                                                                 \
  const size_t across = (size_t)(at ? rows : inner);                                                                             \
  for (i64 i = a0; i < a1; i++) memcpy(fa + (i - a0) * (i64)across, (const E*)row_of(a, i)->data + (at ? r0 : k0), across * sizeof(E)); \
  if (!yt) for (i64 k = 0; k < inner; k++) memcpy(fy + k * cols, (const E*)row_of(y, k0 + k)->data + c0, (size_t)cols * sizeof(E)); \
  else for (i64 b = 0; b < inner; b += 32) for (i64 c = 0; c < cols; c++) {                                                      \
    const E* const from = (const E*)row_of(y, c0 + c)->data + k0;                                                                \
    for (i64 k = b; k < inner && k < b + 32; k++) fy[k * cols + c] = from[k];                                                    \
  }                                                                                                                              \
  if (first) for (i64 i = 0; i < rows * cols; i++) fx[i] = *first;                                                               \
  else for (i64 r = 0; r < rows; r++) memcpy(fx + r * cols, (const E*)row_of(x, r0 + r)->data + c0, (size_t)cols * sizeof(E));   \
  cy_gemm_##E(fx, cols, fa, at ? 1 : inner, at ? rows : 1, fy, cols, rows, inner, cols);                                         \
  for (i64 r = 0; r < rows; r++) memcpy((E*)row_of(x, r0 + r)->data + c0, fx + r * cols, (size_t)cols * sizeof(E));              \
  free(fx);                                                                                                                      \
  return true;                                                                                                                   \
}
ROWS(f32)
ROWS(f64)

/* x[i + j * xs] = y[i * ys + j] for all i < rows, j < cols: in tiles, so that both sides stay in the cache */
#define TURN(E)                                                                                                                  \
void cy_turn_##E(E* x, i64 xs, const E* y, i64 ys, i64 rows, i64 cols) {                                                          \
  enum { N = 16 };                                                                                                               \
  for (i64 i0 = 0; i0 < rows; i0 += N) {                                                                                         \
    const i64 ni = rows - i0 < N ? rows - i0 : N;                                                                                \
    for (i64 j0 = 0; j0 < cols; j0 += N) {                                                                                       \
      const i64 nj = cols - j0 < N ? cols - j0 : N;                                                                              \
      E t[N][N];                                                                                                                 \
      if (ni == N && nj == N) {                                                                                                  \
        for (i64 i = 0; i < N; i++) for (i64 j = 0; j < N; j++) t[j][i] = y[(i0 + i) * ys + j0 + j];                             \
        for (i64 j = 0; j < N; j++) memcpy(x + i0 + (j0 + j) * xs, t[j], sizeof t[j]);                                           \
      } else for (i64 i = 0; i < ni; i++) for (i64 j = 0; j < nj; j++) x[i0 + i + (j0 + j) * xs] = y[(i0 + i) * ys + j0 + j];     \
    }                                                                                                                            \
  }                                                                                                                              \
}
TURN(f32)
TURN(f64)

/* x[r * xr + c] = sum of a[r * ar + k * ak] * y[k * yk + c] over k, starting from `first` */
#define SUMS(E)                                                                                                                  \
void cy_sums_##E(E* x, i64 xr, const E* a, i64 ar, i64 ak, const E* y, i64 yk, i64 rows, i64 inner, i64 cols, E first) {          \
  for (i64 r = 0; r < rows; r++) for (i64 c = 0; c < cols; c++) x[r * xr + c] = first;                                           \
  cy_gemm_##E(x, xr, a, ar, ak, y, yk, rows, inner, cols);                                                                       \
}
SUMS(f32)
SUMS(f64)
