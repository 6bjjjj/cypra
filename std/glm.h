/* Rounding for the module `glm`: processors without SSE4.1 have no instruction for it, and the functions of the C library are calls.
   Numbers from 2^23 on are whole; below, the detour over an int is exact. The sign of a zero is kept. */
#ifndef CY_GLM_H
#define CY_GLM_H
#include "cypra.h"
static inline f32 glb_floorf(f32 x) {
#ifdef __SSE4_1__
  return __builtin_floorf(x);
#else
  if (!(__builtin_fabsf(x) < 8388608.0f)) return x;
  f32 t = (f32)(i32)x;
  return __builtin_copysignf(t - (t > x), x);
#endif
}
static inline f32 glb_roundf(f32 x) { /* halves away from zero */
  if (!(__builtin_fabsf(x) < 8388608.0f)) return x;
  f32 t = (f32)(i32)x, rest = x - t;
  return __builtin_copysignf(t + (rest >= 0.5f) - (rest <= -0.5f), x);
}
static inline f32 glb_evenf(f32 x) { /* halves to the even number: what adding 2^23 does */
  f32 a = __builtin_fabsf(x);
  if (!(a < 8388608.0f)) return x;
  return __builtin_copysignf(a + 8388608.0f - 8388608.0f, x);
}
#endif
