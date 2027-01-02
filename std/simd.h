/* Vector kernels for the module `simd`. One source for every processor: a vector has CYX_W bytes (64 with AVX-512 VNNI, 32 with AVX2,
   otherwise 16) and what the hardware lacks is written with the vector extensions of GNU C.
   The results do not depend on the width: integers are exact, sums of floats always run in 64 lanes that are added up in one fixed
   order, and products and sums are rounded separately (no fused multiply-add).
   With gcc on x86 a program that is not compiled for this very processor contains the kernels in all three widths and picks one when
   it runs. For that the file includes itself: the part between "BODY" and "END OF BODY" is compiled once per width.
   Nothing here checks bounds: that is the job of simd.cyp. Lists arrive as untyped pointers because the C types of list[f32] and
   list[i8] belong to the program. */
#ifndef CYX_BODY
#ifndef CYPRA_SIMD_H
#define CYPRA_SIMD_H
#include "cypra.h"
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#if defined(__x86_64__) || defined(__i386__)
#include <immintrin.h>
#endif

#define CYX_IN static inline __attribute__((always_inline))
/* Loops that disappear, because their variables live in registers, and loops that stay as they are */
#define CYX_FOR(k, n) _Pragma("GCC unroll 16") for (int k = 0; k < (n); k++)
#define CYX_LOOP(k, n) _Pragma("GCC unroll 1") for (int k = 0; k < (n); k++)
#define CYX_L (CYX_W / 4)      /* 32-bit lanes of a vector */
#define CYX_PARTS (64 / CYX_W) /* vectors in 64 bytes */

typedef i32 cyx_i32a __attribute__((aligned(1), may_alias));
/* the first element of a list */
CYX_IN char* cyx_at(const void* list) {
  char* p;
  memcpy(&p, (const char*)list + offsetof(CyListU8, data), sizeof p);
  return p;
}
#define CYX_F(list, i) ((f32*)cyx_at(list) + (i))

/* Names that belong to one width */
#define CYX_PASTE(name, w) name##_##w
#define CYX_NAME_(name, w) CYX_PASTE(name, w)
#define CYX_NAME(name) CYX_NAME_(name, CYX_W)
#define cyx_f CYX_NAME(cyx_f)
#define cyx_i CYX_NAME(cyx_i)
#define cyx_u CYX_NAME(cyx_u)
#define cyx_s CYX_NAME(cyx_s)
#define cyx_us CYX_NAME(cyx_us)
#define cyx_d CYX_NAME(cyx_d)
#define cyx_fm CYX_NAME(cyx_fm)
#define cyx_im CYX_NAME(cyx_im)
#define cyx_dm CYX_NAME(cyx_dm)
#define cyx_u8m CYX_NAME(cyx_u8m)
#define cyx_i8m CYX_NAME(cyx_i8m)
#define cyx_u16m CYX_NAME(cyx_u16m)
#define cyx_u8h CYX_NAME(cyx_u8h)
#define cyx_load CYX_NAME(cyx_load)
#define cyx_store CYX_NAME(cyx_store)
#define cyx_loadi CYX_NAME(cyx_loadi)
#define cyx_set CYX_NAME(cyx_set)
#define cyx_seti CYX_NAME(cyx_seti)
#define cyx_pick CYX_NAME(cyx_pick)
#define cyx_pickf CYX_NAME(cyx_pickf)
#define cyx_from_u8 CYX_NAME(cyx_from_u8)
#define cyx_from_i8 CYX_NAME(cyx_from_i8)
#define cyx_float CYX_NAME(cyx_float)
#define cyx_max CYX_NAME(cyx_max)
#define cyx_top CYX_NAME(cyx_top)
#define cyx_min CYX_NAME(cyx_min)
#define cyx_abs CYX_NAME(cyx_abs)
#define cyx_from_f16 CYX_NAME(cyx_from_f16)
#define cyx_from_bf16 CYX_NAME(cyx_from_bf16)
#define cyx_madd CYX_NAME(cyx_madd)
#define cyx_dp CYX_NAME(cyx_dp)
#define cyx_dp7 CYX_NAME(cyx_dp7)
#define cyx_fold CYX_NAME(cyx_fold)
#define cyx_dot_ CYX_NAME(cyx_dot_)
#define cyx_sum_ CYX_NAME(cyx_sum_)
#define cyx_dot64_ CYX_NAME(cyx_dot64_)
#define cyx_sum64_ CYX_NAME(cyx_sum64_)
#define cyx_dot8_ CYX_NAME(cyx_dot8_)
#define cyx_exp1 CYX_NAME(cyx_exp1)
#define cyx_tanh1 CYX_NAME(cyx_tanh1)
#define cyx_gelu1 CYX_NAME(cyx_gelu1)
#define cyx_axpy_ CYX_NAME(cyx_axpy_)
#define cyx_scale_ CYX_NAME(cyx_scale_)
#define cyx_add_ CYX_NAME(cyx_add_)
#define cyx_mul_ CYX_NAME(cyx_mul_)
#define cyx_exp_ CYX_NAME(cyx_exp_)
#define cyx_tanh_ CYX_NAME(cyx_tanh_)
#define cyx_gelu_ CYX_NAME(cyx_gelu_)
#define cyx_max_ CYX_NAME(cyx_max_)
#define cyx_argmax_ CYX_NAME(cyx_argmax_)
#define cyx_exp_from_ CYX_NAME(cyx_exp_from_)
#define cyx_softmax_ CYX_NAME(cyx_softmax_)
#define cyx_rows_dot_ CYX_NAME(cyx_rows_dot_)
#define cyx_rows_sum_ CYX_NAME(cyx_rows_sum_)
#define cyx_quantise_ CYX_NAME(cyx_quantise_)
#define cyx_q4k CYX_NAME(cyx_q4k)
#define cyx_q6k CYX_NAME(cyx_q6k)
#define cyx_q80 CYX_NAME(cyx_q80)
#define cyx_q40 CYX_NAME(cyx_q40)
#define cyx_q4k_n CYX_NAME(cyx_q4k_n)
#define cyx_q6k_n CYX_NAME(cyx_q6k_n)
#define cyx_q80_n CYX_NAME(cyx_q80_n)
#define cyx_q40_n CYX_NAME(cyx_q40_n)
#define cyx_panels_ CYX_NAME(cyx_panels_)
#define cyx_floats CYX_NAME(cyx_floats)
#define cyx_floats_n CYX_NAME(cyx_floats_n)
#define cyx_float_panels_ CYX_NAME(cyx_float_panels_)
#define CYX_BODY
#if defined(__AVX512F__) && defined(__AVX512BW__) && defined(__AVX512VL__) && defined(__AVX512VNNI__)
#define CYX_W 64
#elif defined(__AVX2__)
#define CYX_W 32
#else
#define CYX_W 16
#if defined(__x86_64__) && defined(__GNUC__) && !defined(__clang__)
#define CYX_PICK
#if defined(_WIN32) && !defined(CY_PLAIN_MOVES)
#define CY_PLAIN_MOVES
/* gcc for Windows keeps vectors on a stack that is aligned to 16 bytes, but stores them there with instructions that need 32 or 64
   (gcc bug 54412). Here the assembler replaces these instructions by those without the condition; they are as fast. b64.h does the same. */
__asm__(".macro vmovaps a:vararg\n vmovups \\a\n.endm\n.macro vmovapd a:vararg\n vmovupd \\a\n.endm\n.macro vmovdqa a:vararg\n vmovdqu \\a\n.endm\n"
        ".macro vmovdqa32 a:vararg\n vmovdqu32 \\a\n.endm\n.macro vmovdqa64 a:vararg\n vmovdqu64 \\a\n.endm");
#endif
#undef CYX_W
#define CYX_W 64
#pragma GCC push_options
#pragma GCC target("avx512f,avx512bw,avx512vl,avx512vnni")
#include "simd.h"
#pragma GCC pop_options
#undef CYX_W
#define CYX_W 32
#pragma GCC push_options
#pragma GCC target("avx2,f16c")
#include "simd.h"
#pragma GCC pop_options
#undef CYX_W
#define CYX_W 16
#endif
#endif
#include "simd.h"
#undef CYX_BODY

/* Bytes of a vector. The variable CYPRA_SIMD of the environment (16, 32 or 64) sets a limit, for tests. */
#ifdef CYX_PICK
static __attribute__((noinline, cold)) int cyx_pick_width(void) {
  const char* t = cy_getenv("CYPRA_SIMD");
  int most = t && *t ? atoi(t) : 64;
  if (most >= 64 && cy_cpu >= 4 && __builtin_cpu_supports("avx512vnni")) return 64;
  return most >= 32 && cy_cpu >= 3 ? 32 : 16;
}
CY_ONE int cyx_width_known;
static inline i64 cyx_width(void) {
  int w = __atomic_load_n(&cyx_width_known, __ATOMIC_RELAXED);
  if (__builtin_expect(!w, 0)) __atomic_store_n(&cyx_width_known, w = cyx_pick_width(), __ATOMIC_RELAXED);
  return w;
}
#define CYX_CALL(name, ...) (cyx_width() == 64 ? name##_64(__VA_ARGS__) : cyx_width() == 32 ? name##_32(__VA_ARGS__) : name##_16(__VA_ARGS__))
#else
static inline i64 cyx_width(void) { return CYX_W; }
#define CYX_CALL(name, ...) name(__VA_ARGS__)
#endif

/* ------------------------------------------------------------------ what simd.cyp and llm/kernels.cyp call: list, position, ... */

#define CYX_B(list, i) ((u8*)cyx_at(list) + (i))
#define CYX_I8(list, i) ((i8*)cyx_at(list) + (i))
#define CYX_I16(list, i) ((i16*)cyx_at(list) + (i))
#define CYX_D(list, i) ((f64*)cyx_at(list) + (i))
static f32 cyx_dot(const void* x, i64 i, const void* y, i64 j, i64 n) { return CYX_CALL(cyx_dot_, CYX_F(x, i), CYX_F(y, j), n); }
static f32 cyx_sum(const void* x, i64 i, i64 n) { return CYX_CALL(cyx_sum_, CYX_F(x, i), NULL, n); }
static f64 cyx_dot64(const void* x, i64 i, const void* y, i64 j, i64 n) { return CYX_CALL(cyx_dot64_, CYX_D(x, i), CYX_D(y, j), n); }
static f64 cyx_sum64(const void* x, i64 i, i64 n) { return CYX_CALL(cyx_sum64_, CYX_D(x, i), NULL, n); }
static i64 cyx_dot_u8i8(const void* x, i64 i, const void* y, i64 j, i64 n) { return CYX_CALL(cyx_dot8_, CYX_B(x, i), CYX_I8(y, j), n); }
static f32 cyx_largest(const void* x, i64 i, i64 n) { return CYX_CALL(cyx_max_, CYX_F(x, i), n); }
static i64 cyx_argmax(const void* x, i64 i, i64 n) { return CYX_CALL(cyx_argmax_, CYX_F(x, i), n); }
static void cyx_axpy(f32 f, const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_axpy_, f, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_scale(f32 f, const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_scale_, f, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_add(const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_add_, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_mul(const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_mul_, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_exp(const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_exp_, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_tanh(const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_tanh_, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_gelu(const void* x, i64 i, const void* y, i64 j, i64 n) { CYX_CALL(cyx_gelu_, CYX_F(x, i), CYX_F(y, j), n); }
static void cyx_softmax(const void* x, i64 i, i64 n) { CYX_CALL(cyx_softmax_, CYX_F(x, i), n); }
static void cyx_copy(const void* x, i64 i, const void* y, i64 j, i64 n) { if (n > 0) memmove(CYX_F(y, j), CYX_F(x, i), (size_t)n * 4); }
static void cyx_copy8(const void* x, i64 i, const void* y, i64 j, i64 n) { if (n > 0) memmove(CYX_B(y, j), CYX_B(x, i), (size_t)n); }
static void cyx_fill(f32 v, const void* y, i64 j, i64 n) { f32* p = CYX_F(y, j); for (i64 k = 0; k < n; k++) p[k] = v; }
static void cyx_rows_dot(const void* a, i64 p, i64 step, i64 rows, const void* x, i64 i, i64 n, const void* out, i64 j) {
  CYX_CALL(cyx_rows_dot_, CYX_F(a, p), step, rows, CYX_F(x, i), n, CYX_F(out, j));
}
static void cyx_rows_sum(const void* w, i64 i, const void* a, i64 p, i64 step, i64 rows, i64 n, const void* out, i64 j) {
  CYX_CALL(cyx_rows_sum_, CYX_F(w, i), CYX_F(a, p), step, rows, n, CYX_F(out, j));
}
/* Bytes to skip in a list[u8] until the address is a multiple of 64 */
static i64 cyx_skip(const void* list) { return (i64)(-(uintptr_t)cyx_at(list) & 63); }
static void cyx_quantise(const void* x, i64 i, i64 n, i64 block, i64 group, const void* q, i64 qi, const void* d, i64 di, const void* s, i64 si) {
  CYX_CALL(cyx_quantise_, CYX_F(x, i), n, block, group, CYX_I8(q, qi), CYX_F(d, di), CYX_I16(s, si));
}
/* Panels lo .. hi - 1 times the vectors k .. k + n - 1 */
static void cyx_panels(i64 kind, const void* w, i64 at, i64 size, i64 lo, i64 hi, i64 rows, i64 cols, const void* q, const void* s, const void* d, i64 k, i64 n, const void* o) {
  i64 block = kind >= 10 ? 256 : 32, group = kind == 14 ? 16 : 32;
  CYX_CALL(cyx_panels_, kind, CYX_B(w, at), size, lo, hi, rows, cols, CYX_I8(q, k * cols), CYX_I16(s, k * (cols / group)), CYX_F(d, k * (cols / block)), n, CYX_F(o, k * rows));
}
static void cyx_float_panels(i64 kind, const void* w, i64 at, i64 size, i64 lo, i64 hi, i64 rows, i64 cols, const void* x, i64 k, i64 n, const void* o) {
  CYX_CALL(cyx_float_panels_, kind, CYX_B(w, at), size, lo, hi, rows, cols, CYX_F(x, k * cols), n, CYX_F(o, k * rows));
}
#endif

#else /* BODY */
typedef f32 cyx_f __attribute__((vector_size(CYX_W)));
typedef i32 cyx_i __attribute__((vector_size(CYX_W)));
typedef u32 cyx_u __attribute__((vector_size(CYX_W)));
typedef i16 cyx_s __attribute__((vector_size(CYX_W)));
typedef u16 cyx_us __attribute__((vector_size(CYX_W)));
typedef f64 cyx_d __attribute__((vector_size(CYX_W)));
/* the same in memory: at any address, of any type */
typedef f32 cyx_fm __attribute__((vector_size(CYX_W), aligned(1), may_alias));
typedef i32 cyx_im __attribute__((vector_size(CYX_W), aligned(1), may_alias));
typedef f64 cyx_dm __attribute__((vector_size(CYX_W), aligned(1), may_alias));
typedef u8 cyx_u8m __attribute__((vector_size(CYX_W / 4), aligned(1), may_alias));
typedef i8 cyx_i8m __attribute__((vector_size(CYX_W / 4), aligned(1), may_alias));
typedef u16 cyx_u16m __attribute__((vector_size(CYX_W / 2), aligned(1), may_alias));
typedef u8 cyx_u8h __attribute__((vector_size(CYX_W / 2), aligned(1), may_alias));


CYX_IN cyx_f cyx_load(const void* p) { return *(const cyx_fm*)p; }
CYX_IN void cyx_store(void* p, cyx_f v) { *(cyx_fm*)p = v; }
CYX_IN cyx_i cyx_loadi(const void* p) { return *(const cyx_im*)p; }
CYX_IN cyx_f cyx_set(f32 x) { return x - (cyx_f){0}; }
CYX_IN cyx_i cyx_seti(i32 x) { return x - (cyx_i){0}; }
CYX_IN cyx_i cyx_pick(cyx_i mask, cyx_i a, cyx_i b) { return (mask & a) | (~mask & b); }
CYX_IN cyx_f cyx_pickf(cyx_i mask, cyx_f a, cyx_f b) { return (cyx_f)cyx_pick(mask, (cyx_i)a, (cyx_i)b); }
CYX_IN cyx_i cyx_from_u8(const void* p) { return __builtin_convertvector(*(const cyx_u8m*)p, cyx_i); }
CYX_IN cyx_i cyx_from_i8(const void* p) { return __builtin_convertvector(*(const cyx_i8m*)p, cyx_i); }
CYX_IN cyx_f cyx_float(cyx_i v) { return __builtin_convertvector(v, cyx_f); }

CYX_IN cyx_f cyx_max(cyx_f a, cyx_f b) {
#if CYX_W == 64
  return (cyx_f)_mm512_max_ps((__m512)a, (__m512)b);
#elif CYX_W == 32
  return (cyx_f)_mm256_max_ps((__m256)a, (__m256)b);
#elif defined(__SSE2__)
  return (cyx_f)_mm_max_ps((__m128)a, (__m128)b);
#else
  return cyx_pickf(a > b, a, b);
#endif
}
/* the largest of the lanes */
CYX_IN f32 cyx_top(cyx_f a) {
#if CYX_W == 64
  return _mm512_reduce_max_ps((__m512)a);
#else
  f32 r = a[0];
  for (int l = 1; l < CYX_L; l++) if (a[l] > r) r = a[l];
  return r;
#endif
}
CYX_IN cyx_f cyx_min(cyx_f a, cyx_f b) {
#if CYX_W == 64
  return (cyx_f)_mm512_min_ps((__m512)a, (__m512)b);
#elif CYX_W == 32
  return (cyx_f)_mm256_min_ps((__m256)a, (__m256)b);
#elif defined(__SSE2__)
  return (cyx_f)_mm_min_ps((__m128)a, (__m128)b);
#else
  return cyx_pickf(a < b, a, b);
#endif
}
CYX_IN cyx_f cyx_abs(cyx_f a) { return (cyx_f)((cyx_i)a & 0x7fffffff); }

/* IEEE half precision and its relative with the exponent of an f32 */
CYX_IN cyx_f cyx_from_f16(const void* p) {
#if CYX_W == 64
  return (cyx_f)_mm512_cvtph_ps(_mm256_loadu_si256(p));
#elif CYX_W == 32 && defined(__F16C__)
  return (cyx_f)_mm256_cvtph_ps(_mm_loadu_si128(p));
#else
  cyx_u h = __builtin_convertvector(*(const cyx_u16m*)p, cyx_u), m = (h & 0x7fff) << 13;
  cyx_f v = (cyx_f)m * 0x1p112f;                      /* right for all but infinities and NaN */
  cyx_i big = (cyx_i)(m >= 0x7c00u << 13);
  return (cyx_f)(cyx_pick(big, (cyx_i)(m | 0x7f800000), (cyx_i)v) | (cyx_i)((h & 0x8000) << 16));
#endif
}
CYX_IN cyx_f cyx_from_bf16(const void* p) { return (cyx_f)(__builtin_convertvector(*(const cyx_u16m*)p, cyx_u) << 16); }

/* In every 32-bit lane: the sum of two products of i16 */
CYX_IN cyx_i cyx_madd(cyx_s a, cyx_s b) {
#if CYX_W == 64
  return (cyx_i)_mm512_madd_epi16((__m512i)a, (__m512i)b);
#elif CYX_W == 32
  return (cyx_i)_mm256_madd_epi16((__m256i)a, (__m256i)b);
#elif defined(__SSE2__)
  return (cyx_i)_mm_madd_epi16((__m128i)a, (__m128i)b);
#else
  cyx_i x = (cyx_i)a, y = (cyx_i)b;
  return (x << 16 >> 16) * (y << 16 >> 16) + (x >> 16) * (y >> 16);
#endif
}
/* In every 32-bit lane: s + the sum of four products u8 * i8 */
CYX_IN cyx_i cyx_dp(cyx_i s, cyx_i a, cyx_i b) {
#if CYX_W == 64
  return (cyx_i)_mm512_dpbusd_epi32((__m512i)s, (__m512i)a, (__m512i)b);
#elif CYX_W == 32 && defined(__AVXVNNI__)
  return (cyx_i)_mm256_dpbusd_avx_epi32((__m256i)s, (__m256i)a, (__m256i)b);
#else
  return s + cyx_madd((cyx_s)a & 255, (cyx_s)b << 8 >> 8) + cyx_madd((cyx_s)((cyx_us)a >> 8), (cyx_s)b >> 8);
#endif
}
/* The same for a <= 127, where the sum of two products fits an i16 */
CYX_IN cyx_i cyx_dp7(cyx_i s, cyx_i a, cyx_i b) {
#if CYX_W == 32 && !defined(__AVXVNNI__)
  return s + (cyx_i)_mm256_madd_epi16(_mm256_maddubs_epi16((__m256i)a, (__m256i)b), _mm256_set1_epi16(1));
#else
  return cyx_dp(s, a, b);
#endif
}

/* ------------------------------------------------------------------ sums of floats */

#define CYX_ACC (64 / CYX_L)
/* 64 lanes added up as a tree: lane k with lane k + 32, then k + 16, and so on */
CYX_IN f32 cyx_fold(cyx_f* s) {
#define CYX_HALVE(n) if (n < CYX_ACC) CYX_FOR(k, n) s[k] += s[k + n];
  CYX_HALVE(8) CYX_HALVE(4) CYX_HALVE(2) CYX_HALVE(1)
#undef CYX_HALVE
#if CYX_W == 64
  return _mm512_reduce_add_ps((__m512)s[0]); /* goes on in the same way */
#else
  f32 t[CYX_L];
  memcpy(t, s, sizeof t);
  for (int n = CYX_L / 2; n; n /= 2) for (int k = 0; k < n; k++) t[k] += t[k + n];
  return t[0];
#endif
}
/* TERM uses a = x[i] and, for two lists, b = y[i]; a rest of fewer than 64 elements is filled up with zeros. */
#define CYX_REDUCE(two, TERM) \
  cyx_f s[CYX_ACC] = {0}; \
  i64 i = 0; \
  for (; i + 64 <= n; i += 64) CYX_FOR(k, CYX_ACC) { \
    cyx_f a = cyx_load(x + i + k * CYX_L), b = two ? cyx_load(y + i + k * CYX_L) : a; \
    s[k] += TERM; \
  } \
  if (i < n) { \
    f32 u[64] = {0}, v[64] = {0}; \
    memcpy(u, x + i, (size_t)(n - i) * 4); \
    if (two) memcpy(v, y + i, (size_t)(n - i) * 4); \
    CYX_FOR(k, CYX_ACC) { \
      cyx_f a = cyx_load(u + k * CYX_L), b = two ? cyx_load(v + k * CYX_L) : a; \
      s[k] += TERM; \
    } \
  } \
  return cyx_fold(s);
static f32 cyx_dot_(const f32* x, const f32* y, i64 n) { CYX_REDUCE(1, a * b) }
static f32 cyx_sum_(const f32* x, const f32* y, i64 n) { CYX_REDUCE(0, a) }

/* The same with doubles, in 32 lanes */
#define CYX_DL (CYX_W / 8)
#define CYX_DACC (32 / CYX_DL)
#define CYX_REDUCE64(two, TERM) \
  cyx_d s[CYX_DACC] = {0}; \
  i64 i = 0; \
  for (; i + 32 <= n; i += 32) CYX_FOR(k, CYX_DACC) { \
    cyx_d a = *(const cyx_dm*)(x + i + k * CYX_DL), b = two ? (cyx_d)*(const cyx_dm*)(y + i + k * CYX_DL) : a; \
    s[k] += TERM; \
  } \
  f64 t[32]; \
  memcpy(t, s, sizeof t); \
  for (int k = 0; i < n; i++, k++) { f64 a = x[i], b = two ? y[i] : a; t[k] += TERM; } \
  for (int m = 16; m; m /= 2) for (int k = 0; k < m; k++) t[k] += t[k + m]; \
  return t[0];
static f64 cyx_dot64_(const f64* x, const f64* y, i64 n) { CYX_REDUCE64(1, a * b) }
static f64 cyx_sum64_(const f64* x, const f64* y, i64 n) { CYX_REDUCE64(0, a) }

/* Sum of a[k] * b[k] for a: u8, b: i8 */
static i64 cyx_dot8_(const u8* a, const i8* b, i64 n) {
  i64 total = 0;
  while (n > 0) { /* a lane grows by less than 2^17 per step */
    i64 m = n < 1 << 16 ? n : 1 << 16, k = 0;
    cyx_i s[4] = {0};
    for (; k + 4 * CYX_W <= m; k += 4 * CYX_W) CYX_FOR(q, 4) s[q] = cyx_dp(s[q], cyx_loadi(a + k + q * CYX_W), cyx_loadi(b + k + q * CYX_W));
    i32 t[4 * CYX_L];
    memcpy(t, s, sizeof t);
    for (int q = 0; q < 4 * CYX_L; q++) total += t[q];
    for (; k < m; k++) total += a[k] * b[k];
    a += m; b += m; n -= m;
  }
  return total;
}

/* ------------------------------------------------------------------ element by element */

/* y[k] = E(a = x[k], b = y[k]); the last elements go through a buffer, so that they get the same operations. */
#define CYX_MAP(name, args, prep, E) \
  static void name args { \
    prep; \
    i64 k = 0; \
    for (; k + CYX_L <= n; k += CYX_L) { cyx_f a = cyx_load(x + k), b = cyx_load(y + k); (void)b; cyx_store(y + k, E); } \
    if (k < n) { \
      f32 u[CYX_L] = {0}, v[CYX_L] = {0}; \
      memcpy(u, x + k, (size_t)(n - k) * 4); \
      memcpy(v, y + k, (size_t)(n - k) * 4); \
      cyx_f a = cyx_load(u), b = cyx_load(v); \
      (void)b; \
      cyx_store(v, E); \
      memcpy(y + k, v, (size_t)(n - k) * 4); \
    } \
  }

/* e^x: x = k ln 2 + r with |r| <= ln 2 / 2, and a polynomial for e^r; error below 2 units in the last place. From 88.73 on the result is
   infinite, below -103.98 it is 0. cyx_max and cyx_min keep a NaN in their second argument. */
CYX_IN cyx_f cyx_exp1(cyx_f x) {
  cyx_f c = cyx_max(cyx_set(-104.0f), cyx_min(cyx_set(89.0f), x));
  cyx_f t = c * 1.44269504088896341f + 12582912.0f, k = t - 12582912.0f;       /* k, rounded, sits in the low bits of t */
  cyx_f r = c - k * 0.693145751953125f - k * 1.42860682030941723212e-6f;       /* ln 2 in two parts */
  cyx_f r2 = r * r, p = r2 * 1.3814547e-3f + (r * 8.3686970e-3f + 4.1668387e-2f);
  p = (p * r2 + (r * 1.6666521e-1f + 4.9999993e-1f)) * r2 + r + 1.0f;
#if CYX_W == 64
  return (cyx_f)_mm512_scalef_ps((__m512)p, (__m512)k);
#else
  cyx_i e = (cyx_i)t - 0x4B400000, half = e >> 1;     /* from -150 to 128: 2^e needs two factors */
  return p * (cyx_f)((half + 127) << 23) * (cyx_f)((e - half + 127) << 23);
#endif
}
/* tanh: an odd polynomial near 0, otherwise 1 - 2 / (e^2x + 1) */
CYX_IN cyx_f cyx_tanh1(cyx_f x) {
  cyx_f a = cyx_abs(x), z = x * x;
  cyx_f p = z * -5.70498872745e-3f + 2.06390887954e-2f;
  p = p * z - 5.37397155531e-2f;
  p = p * z + 1.33314422036e-1f;
  p = p * z - 3.33332819422e-1f;
  p = p * z * a + a;
  cyx_f r = cyx_pickf(a < 0.625f, p, 1.0f - 2.0f / (cyx_exp1(a + a) + 1.0f));
  return (cyx_f)((cyx_i)r | ((cyx_i)x & (i32)0x80000000));
}
/* x (1 + tanh u) / 2 = x / (1 + e^-2u) */
CYX_IN cyx_f cyx_gelu1(cyx_f x) { return x / (1.0f + cyx_exp1(-1.59576912160573071176f * x * (1.0f + 0.044715f * x * x))); }

CYX_MAP(cyx_axpy_, (f32 f, const f32* x, f32* y, i64 n), cyx_f s = cyx_set(f), a * s + b)
CYX_MAP(cyx_scale_, (f32 f, const f32* x, f32* y, i64 n), cyx_f s = cyx_set(f), a * s)
CYX_MAP(cyx_add_, (const f32* x, f32* y, i64 n), , a + b)
CYX_MAP(cyx_mul_, (const f32* x, f32* y, i64 n), , a * b)
CYX_MAP(cyx_exp_, (const f32* x, f32* y, i64 n), , cyx_exp1(a))
CYX_MAP(cyx_tanh_, (const f32* x, f32* y, i64 n), , cyx_tanh1(a))
CYX_MAP(cyx_gelu_, (const f32* x, f32* y, i64 n), , cyx_gelu1(a))

/* The largest element, or its position (the first of several) when `where` is set; n > 0. NaN is passed over. */
static f32 cyx_max_(const f32* x, i64 n) {
  cyx_f m = cyx_set(-__builtin_inff());
  i64 k = 0;
  for (; k + CYX_L <= n; k += CYX_L) m = cyx_max(cyx_load(x + k), m);
  f32 r = cyx_top(m);
  for (; k < n; k++) if (x[k] > r) r = x[k];
  return r;
}
static i64 cyx_argmax_(const f32* p, i64 n) {
  f32 best = cyx_max_(p, n);
  for (i64 k = 0; k < n; k++) if (p[k] == best) return k;
  return 0;
}

/* e^x[k] / sum; the largest exponent is made 0 first */
CYX_MAP(cyx_exp_from_, (f32 f, const f32* x, f32* y, i64 n), cyx_f s = cyx_set(f), cyx_exp1(a - s))
static void cyx_softmax_(f32* p, i64 n) {
  cyx_exp_from_(cyx_max_(p, n), p, p, n);
  cyx_scale_(1.0f / cyx_sum_(p, p, n), p, p, n);
}

/* out[r] = sum over c of a[r * step + c] * x[c]: the scores of one query for many keys. Each row is cyx_dot. */
static void cyx_rows_dot_(const f32* a, i64 step, i64 rows, const f32* x, i64 n, f32* o) {
  for (i64 r = 0; r < rows; r++) o[r] = cyx_dot_(a + r * step, x, n);
}
/* out[c] += sum over r of w[r] * a[r * step + c], rows from first to last */
static void cyx_rows_sum_(const f32* f, const f32* m, i64 step, i64 rows, i64 n, f32* o) {
  i64 r = 0;
  for (; r + 4 <= rows; r += 4) {
    const f32* x = m + r * step;
    cyx_f f0 = cyx_set(f[r]), f1 = cyx_set(f[r + 1]), f2 = cyx_set(f[r + 2]), f3 = cyx_set(f[r + 3]);
    i64 k = 0;
    for (; k + CYX_L <= n; k += CYX_L)
      cyx_store(o + k, cyx_load(o + k) + cyx_load(x + k) * f0 + cyx_load(x + step + k) * f1 + cyx_load(x + 2 * step + k) * f2 + cyx_load(x + 3 * step + k) * f3);
    for (; k < n; k++) o[k] = o[k] + x[k] * f[r] + x[step + k] * f[r + 1] + x[2 * step + k] * f[r + 2] + x[3 * step + k] * f[r + 3];
  }
  for (; r < rows; r++) cyx_axpy_(f[r], m + r * step, o, n);
}

/* ------------------------------------------------------------------ products with quantised matrices */

/* x[k] = d[b] * q[k] + rounding error, with |q| <= 127, one factor per `block` elements (32 or 256);
   s = sums of `group` neighbours of q (16 or 32). n is a multiple of block. */
static void cyx_quantise_(const f32* x, i64 n, i64 block, i64 group, i8* q, f32* d, i16* s) {
  const cyx_i ones = cyx_seti(0x01010101);
  for (i64 b = 0; b < n; b += block) {
    cyx_f m0 = {0}, m1 = {0};
    for (i64 k = 0; k < block; k += 2 * CYX_L) {
      m0 = cyx_max(m0, cyx_abs(cyx_load(x + b + k)));
      m1 = cyx_max(m1, cyx_abs(cyx_load(x + b + k + CYX_L)));
    }
    f32 top = cyx_top(cyx_max(m0, m1)), f = top > 0 ? 127.0f / top : 0;
    *d++ = top > 0 ? 1.0f / f : 0;
    for (i64 k = 0; k < block; k += CYX_L) { /* rounded by an addition that leaves no room for a fraction */
      cyx_i v = (cyx_i)(cyx_load(x + b + k) * f + 12582912.0f) - 0x4B400000;
      *(cyx_i8m*)(q + b + k) = __builtin_convertvector(v, cyx_i8m);
    }
    for (i64 k = 0; k < block; k += 32) {
      i32 t[8]; /* sums of 4 */
#if CYX_W == 64
      _mm256_storeu_si256((void*)t, _mm256_dpbusd_epi32(_mm256_setzero_si256(), _mm256_set1_epi8(1), _mm256_loadu_si256((const void*)(q + b + k))));
#else
      for (int l = 0; l < 32; l += CYX_W) *(cyx_im*)(t + l / 4) = cyx_dp7((cyx_i){0}, ones, cyx_loadi(q + b + k + l));
#endif
      i32 s0 = t[0] + t[1] + t[2] + t[3], s1 = t[4] + t[5] + t[6] + t[7];
      if (group == 32) *s++ = (i16)(s0 + s1); else { s[0] = (i16)s0; s[1] = (i16)s1; s += 2; }
    }
  }
}

/* A panel holds 16 rows. Four neighbours of each row stand together, so 64 bytes are 16 rows times 4 columns, and one instruction
   multiplies them with 4 elements of x. The layouts are described in llm/kernels.cyp, which makes them.
   w: the panel; x, s, d: M vectors from cyx_quantise, xn, sn and dn apart; o: 16 results per vector, `on` apart. */
#define CYX_PANEL(name) CYX_IN void name(const u8* w, i64 blocks, const i8* x, i64 xn, const i16* s, i64 sn, const f32* d, i64 dn, f32* o, i64 on, const int M)
#define CYX_X4(m, c) cyx_seti(*(const cyx_i32a*)(x + (m) * xn + (c)))

/* 256 columns: f16 d[16], f16 dmin[16], u8 scale[8][16], u8 min[4][16][2], then 32 * 64 bytes with two 4-bit weights */
CYX_PANEL(cyx_q4k) {
  cyx_f t[4][CYX_PARTS] = {0};
  for (i64 b = 0; b < blocks; b++, w += 2368, x += 256, s += 8, d++) CYX_LOOP(p, CYX_PARTS) {
    cyx_i sum[4], low[4];
    CYX_FOR(m, M) sum[m] = low[m] = (cyx_i){0};
    CYX_LOOP(g, 8) {
      cyx_i a[4];
      CYX_FOR(m, M) a[m] = (cyx_i){0};
      CYX_FOR(v, 4) {
        cyx_i u = cyx_loadi(w + 320 + (g * 4 + v) * 64 + p * CYX_W), u0 = u & 0x0f0f0f0f, u1 = (cyx_i)((cyx_u)u >> 4) & 0x0f0f0f0f;
        CYX_FOR(m, M) a[m] = cyx_dp7(cyx_dp7(a[m], u0, CYX_X4(m, g * 32 + v * 8)), u1, CYX_X4(m, g * 32 + v * 8 + 4));
      }
      cyx_i f = cyx_from_u8(w + 64 + g * 16 + p * CYX_L);
      CYX_FOR(m, M) sum[m] += a[m] * f;
    }
    CYX_LOOP(g, 4) {
      cyx_s u = __builtin_convertvector(*(const cyx_u8h*)(w + 192 + g * 32 + p * CYX_W / 2), cyx_s);
      CYX_FOR(m, M) low[m] += cyx_madd(u, (cyx_s)cyx_seti(*(const cyx_i32a*)(s + m * sn + g * 2)));
    }
    cyx_f f = cyx_from_f16(w + p * CYX_L * 2), g = cyx_from_f16(w + 32 + p * CYX_L * 2);
    CYX_FOR(m, M) t[m][p] += (cyx_float(sum[m]) * f - cyx_float(low[m]) * g) * d[m * dn];
  }
  CYX_FOR(m, M) memcpy(o + m * on, t[m], 64);
}

/* 256 columns: f16 d[16], 32 bytes unused, i8 scale[16][16], then 16 times 3 * 64 bytes with four 6-bit weights: the first three in the
   low bits, the fourth in the upper two bits of all three. Weights are stored with 32 added. */
CYX_PANEL(cyx_q6k) {
  cyx_f t[4][CYX_PARTS] = {0};
  for (i64 b = 0; b < blocks; b++, w += 3392, x += 256, s += 16, d++) CYX_LOOP(p, CYX_PARTS) {
    cyx_i sum[4];
    CYX_FOR(m, M) sum[m] = (cyx_i){0};
    CYX_LOOP(g, 16) {
      const u8* q = w + 320 + g * 192 + p * CYX_W;
      cyx_i a = cyx_loadi(q), b = cyx_loadi(q + 64), c = cyx_loadi(q + 128), e[4];
      cyx_i h = ((cyx_i)((cyx_u)a >> 6) & 0x03030303) | ((cyx_i)((cyx_u)b >> 4) & 0x0c0c0c0c) | ((cyx_i)((cyx_u)c >> 2) & 0x30303030);
      a &= 0x3f3f3f3f; b &= 0x3f3f3f3f; c &= 0x3f3f3f3f;
      CYX_FOR(m, M) {
        e[m] = cyx_dp7(cyx_seti(-32 * s[m * sn + g]), a, CYX_X4(m, g * 16));
        e[m] = cyx_dp7(e[m], b, CYX_X4(m, g * 16 + 4));
        e[m] = cyx_dp7(e[m], c, CYX_X4(m, g * 16 + 8));
        e[m] = cyx_dp7(e[m], h, CYX_X4(m, g * 16 + 12));
      }
      cyx_i f = cyx_from_i8(w + 64 + g * 16 + p * CYX_L);
      CYX_FOR(m, M) sum[m] += e[m] * f;
    }
    cyx_f f = cyx_from_f16(w + p * CYX_L * 2);
    CYX_FOR(m, M) t[m][p] += cyx_float(sum[m]) * f * d[m * dn];
  }
  CYX_FOR(m, M) memcpy(o + m * on, t[m], 64);
}

/* All factors f16 d[blocks][16] (filled up to 64 bytes), then per 32 columns 8 * 64 bytes. Weights are stored with 128 added. */
CYX_PANEL(cyx_q80) {
  cyx_f t[4][CYX_PARTS] = {0};
  const u8* q = w + (blocks * 32 + 63) / 64 * 64;
  for (i64 b = 0; b < blocks; b++, w += 32, q += 512, x += 32, s++, d++) CYX_LOOP(p, CYX_PARTS) {
    cyx_i a[4];
    CYX_FOR(m, M) a[m] = cyx_seti(-128 * s[m * sn]);
    CYX_FOR(v, 8) {
      cyx_i u = cyx_loadi(q + v * 64 + p * CYX_W);
      CYX_FOR(m, M) a[m] = cyx_dp(a[m], u, CYX_X4(m, v * 4));
    }
    cyx_f f = cyx_from_f16(w + p * CYX_L * 2);
    CYX_FOR(m, M) t[m][p] += cyx_float(a[m]) * f * d[m * dn];
  }
  CYX_FOR(m, M) memcpy(o + m * on, t[m], 64);
}

/* All factors f16 d[blocks][16] (filled up to 64 bytes), then per 32 columns 4 * 64 bytes with two weights of 4 bits, 8 added. */
CYX_PANEL(cyx_q40) {
  cyx_f t[4][CYX_PARTS] = {0};
  const u8* q = w + (blocks * 32 + 63) / 64 * 64;
  for (i64 b = 0; b < blocks; b++, w += 32, q += 256, x += 32, s++, d++) CYX_LOOP(p, CYX_PARTS) {
    cyx_i a[4];
    CYX_FOR(m, M) a[m] = cyx_seti(-8 * s[m * sn]);
    CYX_FOR(v, 4) {
      cyx_i u = cyx_loadi(q + v * 64 + p * CYX_W), u0 = u & 0x0f0f0f0f, u1 = (cyx_i)((cyx_u)u >> 4) & 0x0f0f0f0f;
      CYX_FOR(m, M) a[m] = cyx_dp7(cyx_dp7(a[m], u0, CYX_X4(m, v * 8)), u1, CYX_X4(m, v * 8 + 4));
    }
    cyx_f f = cyx_from_f16(w + p * CYX_L * 2);
    CYX_FOR(m, M) t[m][p] += cyx_float(a[m]) * f * d[m * dn];
  }
  CYX_FOR(m, M) memcpy(o + m * on, t[m], 64);
}

/* Several vectors at a time as long as there are enough: the weights are unpacked only once for them. With 32 registers 4, else 2. */
#define CYX_M (CYX_W == 64 ? 4 : 2)
#define CYX_DRIVER(kernel) \
  i64 k = 0; \
  for (; k + CYX_M <= n; k += CYX_M) kernel(w, blocks, x + k * xn, xn, s + k * sn, sn, d + k * dn, dn, o + k * on, on, CYX_M); \
  for (; k < n; k++) kernel(w, blocks, x + k * xn, xn, s + k * sn, sn, d + k * dn, dn, o + k * on, on, 1);
#define CYX_DRIVEN(name, kernel) \
  static __attribute__((noinline)) void name(const u8* w, i64 blocks, const i8* x, i64 xn, const i16* s, i64 sn, const f32* d, i64 dn, f32* o, i64 on, i64 n) { CYX_DRIVER(kernel) }
CYX_DRIVEN(cyx_q4k_n, cyx_q4k)
CYX_DRIVEN(cyx_q6k_n, cyx_q6k)
CYX_DRIVEN(cyx_q80_n, cyx_q80)
CYX_DRIVEN(cyx_q40_n, cyx_q40)

/* Panels lo .. hi of `rows` rows in all, `size` bytes each, times n vectors: o[k * rows + r]. kind = ggml type: 2, 8, 12, 14 */
static void cyx_panels_(i64 kind, const u8* w, i64 size, i64 lo, i64 hi, i64 rows, i64 cols, const i8* q, const i16* s, const f32* d, i64 n, f32* o) {
  i64 block = kind >= 10 ? 256 : 32, blocks = cols / block, sn = kind == 14 ? cols / 16 : cols / 32;
  void (*f)(const u8*, i64, const i8*, i64, const i16*, i64, const f32*, i64, f32*, i64, i64) = kind == 12 ? cyx_q4k_n : kind == 14 ? cyx_q6k_n : kind == 8 ? cyx_q80_n : cyx_q40_n;
  for (i64 p = lo; p < hi; p++) {
    i64 left = rows - p * 16;
    if (left >= 16) f(w + p * size, blocks, q, cols, s, sn, d, blocks, o + p * 16, rows, n);
    else for (i64 k = 0; k < n; k++) { /* the last panel is filled up with rows of zeros */
      f32 t[16];
      f(w + p * size, blocks, q + k * cols, cols, s + k * sn, sn, d + k * blocks, blocks, t, 16, 1);
      memcpy(o + k * rows + p * 16, t, (size_t)left * 4);
    }
  }
}

/* The same for floats: 16 rows of one column stand together, as f32 (kind 0) or bf16 (kind 30). Column c belongs to sum c % 4. */
CYX_IN void cyx_floats(const u8* w, i64 cols, const f32* x, f32* o, i64 on, const int wide, const int M) {
  CYX_LOOP(p, CYX_PARTS) {
    cyx_f a[4][4];
    CYX_FOR(m, M) CYX_FOR(k, 4) a[m][k] = (cyx_f){0};
    const u8* v = w + p * CYX_L * (wide ? 4 : 2);
#define CYX_COL(k) { cyx_f u = wide ? cyx_load(v + (c + k) * 64) : cyx_from_bf16(v + (c + k) * 32); CYX_FOR(m, M) a[m][k] += u * x[m * cols + c + k]; }
    i64 c = 0;
    for (; c + 4 <= cols; c += 4) { CYX_COL(0) CYX_COL(1) CYX_COL(2) CYX_COL(3) }
    if (c < cols) CYX_COL(0)
    if (c + 1 < cols) CYX_COL(1)
    if (c + 2 < cols) CYX_COL(2)
#undef CYX_COL
    CYX_FOR(m, M) cyx_store(o + m * on + p * CYX_L, (a[m][0] + a[m][1]) + (a[m][2] + a[m][3]));
  }
}
static __attribute__((noinline)) void cyx_floats_n(const u8* w, i64 cols, const f32* x, f32* o, i64 on, i64 n, int wide) {
  i64 k = 0;
  for (; k + CYX_M <= n; k += CYX_M) {
    if (wide) cyx_floats(w, cols, x + k * cols, o + k * on, on, 1, CYX_M); else cyx_floats(w, cols, x + k * cols, o + k * on, on, 0, CYX_M);
  }
  for (; k < n; k++) {
    if (wide) cyx_floats(w, cols, x + k * cols, o + k * on, on, 1, 1); else cyx_floats(w, cols, x + k * cols, o + k * on, on, 0, 1);
  }
}
static void cyx_float_panels_(i64 kind, const u8* w, i64 size, i64 lo, i64 hi, i64 rows, i64 cols, const f32* x, i64 n, f32* o) {
  for (i64 p = lo; p < hi; p++) {
    i64 left = rows - p * 16;
    if (left >= 16) cyx_floats_n(w + p * size, cols, x, o + p * 16, rows, n, kind != 30);
    else for (i64 k = 0; k < n; k++) {
      f32 t[16];
      cyx_floats_n(w + p * size, cols, x + k * cols, t, 16, 1, kind != 30);
      memcpy(o + k * rows + p * 16, t, (size_t)left * 4);
    }
  }
}
#endif /* END OF BODY */
