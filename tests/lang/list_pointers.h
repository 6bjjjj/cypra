/* For list_pointers.cyp: C code that sees the elements of a list as an array of structs */
#include <stdint.h>
typedef struct { float x, y; } LpPoint;
typedef struct { LpPoint at; int32_t id; uint8_t on; } LpBody;
static double lp_sum(const void* p, int64_t n) {
  const LpBody* b = (const LpBody*)p;
  double s = 0;
  for (int64_t i = 0; i < n; i++) s += b[i].at.x * 100 + b[i].at.y * 10 + b[i].id + (b[i].on ? 0.5 : 0);
  return s;
}
static void lp_move(void* p, int64_t n, float dx) {
  LpBody* b = (LpBody*)p;
  for (int64_t i = 0; i < n; i++) b[i].at.x += dx, b[i].on = !b[i].on;
}
static int64_t lp_pairs(const void* p, int64_t n) {
  const struct { int64_t a; double b; }* t = p;
  int64_t s = 0;
  for (int64_t i = 0; i < n; i++) s += t[i].a * (int64_t)t[i].b;
  return s;
}
