/* The macros for lanes in runtime/gen.h as a processor sees them that is no x86, against plain C; build_test.py cuts them out as lanes_part.h. */
#include <stdint.h>
#include <stdio.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>
#include <time.h>
typedef int64_t i64; typedef uint64_t u64; typedef uint32_t u32; typedef int32_t i32; typedef double f64;
#define CY_INLINE static inline
#define CY_LIKELY(x) (x)
#define CY_UNUSED __attribute__((unused))
#define CY_COLD
#define CY_RANGE_MAX (1ll << 62)
#undef __x86_64__
#include "lanes_part.h"
int main(void) {
  typedef BG_MASK_F(0) F; typedef BG_MASK_I(0) I; typedef BG_MASK_U(0) U;
  int bad = 0; const f64 fs[] = { 0.0, -0.0, 1.5, -2.25, 1e300, INFINITY, 9.0, 1e-310 }; const i64 is[] = { 0, 1, -1, 7, -8, 1ll << 40, -(1ll << 50), (1ll << 51) - 1 };
  for (int a = 0; a < 8; a++) for (int b = 0; b < 8; b++) {
    F x = { fs[a], fs[b] }; I i = { is[a], is[b] }; I m = (I)(x > BG_MASK_ALL_F(F, 1.0));
    F p = BG_MASK_PICK(0, m, x, BG_MASK_ALL_F(F, -0.0)); I s = BG_MASK_SAR(I, U, i, 3); F c = BG_MASK_I2F(F, i); F r = BG_MASK_SQRT(0, x * x);
    for (int k = 0; k < 2; k++) { f64 v = k ? fs[b] : fs[a]; i64 w = k ? is[b] : is[a]; f64 q = v > 1.0 ? v : -0.0; if (memcmp(&(f64){ p[k] }, &q, 8)) bad++, printf("pick %g -> %g\n", v, p[k]); if (s[k] != w >> 3) bad++, printf("sar %lld\n", (long long)w); if (c[k] != (f64)w) bad++, printf("i2f %lld %g\n", (long long)w, c[k]); if (r[k] != sqrt(v * v)) bad++, printf("sqrt %g %g\n", v, r[k]); }
    if ((BG_MASK_ANY(0, m) != 0) != (fs[a] > 1.0 || fs[b] > 1.0)) bad++, printf("any %d %d\n", a, b);
    U u = (U)BG_MASK_MULU(0, ((I){ 123456789, 4000000000ll }), BG_MASK_ALL_I(I, 4294967295ll)); if (u[0] != 123456789ull * 4294967295ull || u[1] != 4000000000ull * 4294967295ull) bad++, printf("mulu\n");
  }
  BgPace pace = { 0 }; int ways[4] = { 0 }; for (int k = 0; k < 1000; k++) { int w = bg_pace(&pace, 100, 8); ways[w]++; if (w > 1) bg_pace_note(&pace, w, w == 3 ? 1000 : 4000, 8); } bad += pace.plain;
  printf("%d wrong; ways: %d plain, %d lanes, %d timed\n", bad, ways[0], ways[1], ways[2] + ways[3]);
}
