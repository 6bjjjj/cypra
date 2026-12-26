/* for wide_header.cyp: functions of a C header that exist for several levels of processors */
#include "cypra.h"
static inline u32 wh_add(u32 a, u32 b) { return a > 255 - b ? 255 : a + b; }
CY_LEVELS(void, wh_brighten, (void* p, i64 n, i64 by), (p, n, by)) {
  u8* d = p;
  if (cy_level >= 3) for (i64 i = 0; i < n; i++) d[i] = (u8)wh_add(d[i], (u32)by);
  else for (i64 i = n; i-- > 0;) d[i] = (u8)wh_add(d[i], (u32)by);
}
CY_LEVELS(i64, wh_bits, (void* p, i64 n), (p, n)) {
  const u64* d = p;
  i64 r = 0;
  for (i64 i = 0; i < n; i++) r += cy_popcount(d[i]);
  return r;
}
CY_LEVELS(f64, wh_sum, (void* p, i64 n), (p, n)) {
  const f32* d = p;
  f64 r = 0;
  for (i64 i = 0; i < n; i++) r += (f64)d[i] * 0.5;
  return r;
}
static i64 wh_level(void) { return cy_cpu; }
static i64 wh_described(void) { return (i64)strlen(cy_cpu_describe()) > 10; }
