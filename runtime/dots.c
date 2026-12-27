/* Many sums of products at once. A sum

     s = first;  for (k = 0; k < n; k++) s += a[k] * b[k];

   has to wait for each addition before it can begin the next one, whatever the program is written in: the order of the additions is part of
   the result. Several sums do not have to wait for one another. When a program calculates the same sum for a list and many others, or for
   many lists with many others (`[[dot(row, column) for column in columns] for row in a]`), cgen/dots.rs calls cy_dots_*, which adds to a tile
   of sums in every step. Each sum gets the same additions in the same order as in the loops, without fused operations: the bits are the same.
   One thread does it all; a program that wants several calls it in several. */
#include "cypra.h"
#include <stdlib.h>
#include <string.h>
#if defined(__x86_64__) && defined(__GNUC__) && !defined(CY_NO_WIDE)
#include <immintrin.h>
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
  KC = 256, /* numbers of each list that are used at once */
  RC = 96,  /* rows for which a copy of the columns is used, so that their numbers stay in the second cache */
  ALIGN = 64
};
typedef struct __attribute__((may_alias)) AnyList { CY_LIST_FIELDS(void) } AnyList;

#ifdef __clang__ /* elements of two vectors, counted through both, in a new order */
#define MIX(a, b, ...) __builtin_shufflevector(a, b, __VA_ARGS__)
#else
#define MIX(a, b, ...) __builtin_shuffle(a, b, (M_){ __VA_ARGS__ })
#endif
/* to[k * step + i] = from[i][k] for i < 4, k < n */
typedef f64 D4 __attribute__((vector_size(32), aligned(8), may_alias));
typedef i64 I4 __attribute__((vector_size(32)));
typedef f32 F4 __attribute__((vector_size(16), aligned(4), may_alias));
typedef int J4 __attribute__((vector_size(16)));
#define COLUMNS4(E, to, step, from, n) do { \
  __typeof__(_Generic((E)0, f64: (D4){ 0 }, default: (F4){ 0 })) *q_; \
  typedef __typeof__(_Generic((E)0, f64: (I4){ 0 }, default: (J4){ 0 })) M_; \
  typedef __typeof__(*q_) V_; \
  const E *const f0_ = (from)[0], *const f1_ = (from)[1], *const f2_ = (from)[2], *const f3_ = (from)[3]; \
  E* const to_ = (to); \
  const i64 step_ = (step); \
  i64 k_ = 0; \
  for (; k_ + 4 <= (n); k_ += 4) { \
    const V_ a_ = *(const V_*)(f0_ + k_), b_ = *(const V_*)(f1_ + k_), c_ = *(const V_*)(f2_ + k_), d_ = *(const V_*)(f3_ + k_); \
    const V_ ab_ = MIX(a_, b_, 0, 4, 2, 6), AB_ = MIX(a_, b_, 1, 5, 3, 7); \
    const V_ cd_ = MIX(c_, d_, 0, 4, 2, 6), CD_ = MIX(c_, d_, 1, 5, 3, 7); \
    *(V_*)(to_ + k_ * step_) = MIX(ab_, cd_, 0, 1, 4, 5); \
    *(V_*)(to_ + (k_ + 1) * step_) = MIX(AB_, CD_, 0, 1, 4, 5); \
    *(V_*)(to_ + (k_ + 2) * step_) = MIX(ab_, cd_, 2, 3, 6, 7); \
    *(V_*)(to_ + (k_ + 3) * step_) = MIX(AB_, CD_, 2, 3, 6, 7); \
  } \
  for (; k_ < (n); k_++) { to_[k_ * step_] = f0_[k_]; to_[k_ * step_ + 1] = f1_[k_]; to_[k_ * step_ + 2] = f2_[k_]; to_[k_ * step_ + 3] = f3_[k_]; } \
} while (0)

#define CY_DOTS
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
#define MASKS 0
#include "gemm.h"
#define NAME half_f32
#define E f32
#define S ps
#define B 32
#define V 2
#define MR 6
#define TARGET T256
#define MASKS 0
#include "gemm.h"
#define NAME wide_f64
#define E f64
#define S pd
#define B 64
#define V 3
#define MR 8
#define TARGET T512
#define MASKS 0
#include "gemm.h"
#define NAME half_f64
#define E f64
#define S pd
#define B 32
#define V 2
#define MR 6
#define TARGET T256
#define MASKS 0
#include "gemm.h"
#endif

/* How many products has every sum of a list of `a` with a list of `y`, when it ends with the shorter one? -1 when that differs, or when `x`,
   which grows, is one of the lists: then the loops have to do the work. `whole`: 1 when no list of y, 2 when no list of a may be shorter. */
i64 cy_dots_len(const void* x, const void* a, i64 rows, const void* y, i64 cols, int whole) {
  const AnyList *const *const as = a, *const *const ys = y;
  i64 al = INT64_MAX, am = 0, yl = INT64_MAX, ym = 0;
  for (i64 r = 0; r < rows; r++) {
    const i64 n = CY_LEN(as[r]);
    if (n < al) al = n;
    if (n > am) am = n;
    if ((const void*)as[r] == x) return -1;
  }
  for (i64 c = 0; c < cols; c++) {
    const i64 n = CY_LEN(ys[c]);
    if (n < yl) yl = n;
    if (n > ym) ym = n;
    if ((const void*)ys[c] == x) return -1;
  }
  if (al == am && yl >= am) return whole == 2 && ym > am ? -1 : am;
  if (yl == ym && al >= ym) return whole == 1 ? -1 : ym;
  return -1;
}
#define DOTS(E)                                                                                                                  \
void cy_dots_##E(const void* x, const void* a, i64 rows, const void* y, i64 cols, i64 inner, E first) {                          \
  const i64 deep = inner < KC ? inner : KC, size = deep * (64 / (i64)sizeof(E) * 3 + (rows < RC ? rows : RC));                   \
  _Alignas(ALIGN) E few[1024];                                                                                                   \
  void* const more = size > 1024 ? malloc((size_t)size * sizeof(E) + ALIGN) : NULL;                                              \
  if (size > 1024 && !more) cy_raise(CY_E_MEMORY, NULL, "out of memory");                                                        \
  E* const room = more ? (E*)(((uintptr_t)more + ALIGN - 1) & ~(uintptr_t)(ALIGN - 1)) : few;                                    \
  KERNEL(E)(x, a, rows, y, cols, inner, first, room);                                                                            \
  free(more);                                                                                                                    \
}
#if DISPATCH
#define KERNEL(E) (cy_cpu >= 4 ? wide_##E##_dots : cy_cpu >= 3 ? half_##E##_dots : plain_##E##_dots)
#else
#define KERNEL(E) plain_##E##_dots
#endif
DOTS(f32)
DOTS(f64)
