/* Noise for many points at once, for the module `noise`: the arithmetic of noise.cyp, 16, 8 or 4 points at a time. The operations and their order
   are the same as there, so the results are the same bits on every processor (the sign of a zero may differ). Included once per width by itself,
   like simd.h, which provides the vectors. noise.cyp has checked the lengths of all lists. */
#ifndef CYN_BODY
#ifndef CYPRA_NOISE_H
#define CYPRA_NOISE_H
#include "simd.h"
#define CYN_BODY
#ifdef CYX_PICK
#undef CYX_W
#define CYX_W 64
#pragma GCC push_options
#pragma GCC target("avx512f,avx512bw,avx512vl,avx512vnni,avx512vbmi")
#include "noise.h"
#pragma GCC pop_options
#undef CYX_W
#define CYX_W 32
#pragma GCC push_options
#pragma GCC target("avx2,f16c")
#include "noise.h"
#pragma GCC pop_options
#undef CYX_W
#define CYX_W 16
#endif
#include "noise.h"
#undef CYN_BODY

/* The table of the Python package `noise`: Ken Perlin's permutation of 0..255, its numbers % 12, their directions for gradient noise. As a list of
   the program that lies outside of every heap: the collectors pass over it, and noise.cyp never changes or hands it out. */
static const u8 cyn_plain_[772] = {
  151, 160, 137, 91, 90, 15, 131, 13, 201, 95, 96, 53, 194, 233, 7, 225, 140, 36, 103, 30, 69, 142, 8, 99, 37, 240, 21, 10, 23, 190, 6, 148,
  247, 120, 234, 75, 0, 26, 197, 62, 94, 252, 219, 203, 117, 35, 11, 32, 57, 177, 33, 88, 237, 149, 56, 87, 174, 20, 125, 136, 171, 168, 68, 175,
  74, 165, 71, 134, 139, 48, 27, 166, 77, 146, 158, 231, 83, 111, 229, 122, 60, 211, 133, 230, 220, 105, 92, 41, 55, 46, 245, 40, 244, 102, 143, 54,
  65, 25, 63, 161, 1, 216, 80, 73, 209, 76, 132, 187, 208, 89, 18, 169, 200, 196, 135, 130, 116, 188, 159, 86, 164, 100, 109, 198, 173, 186, 3, 64,
  52, 217, 226, 250, 124, 123, 5, 202, 38, 147, 118, 126, 255, 82, 85, 212, 207, 206, 59, 227, 47, 16, 58, 17, 182, 189, 28, 42, 223, 183, 170, 213,
  119, 248, 152, 2, 44, 154, 163, 70, 221, 153, 101, 155, 167, 43, 172, 9, 129, 22, 39, 253, 19, 98, 108, 110, 79, 113, 224, 232, 178, 185, 112, 104,
  218, 246, 97, 228, 251, 34, 242, 193, 238, 210, 144, 12, 191, 179, 162, 241, 81, 51, 145, 235, 249, 14, 239, 107, 49, 192, 214, 31, 181, 199, 106, 157,
  184, 84, 204, 176, 115, 121, 50, 45, 127, 4, 150, 254, 138, 236, 205, 93, 222, 114, 67, 29, 24, 72, 243, 141, 128, 195, 78, 66, 215, 61, 156, 180,
  7, 4, 5, 7, 6, 3, 11, 1, 9, 11, 0, 5, 2, 5, 7, 9, 8, 0, 7, 6, 9, 10, 8, 3, 1, 0, 9, 10, 11, 10, 6, 4,
  7, 0, 6, 3, 0, 2, 5, 2, 10, 0, 3, 11, 9, 11, 11, 8, 9, 9, 9, 4, 9, 5, 8, 3, 6, 8, 5, 4, 3, 0, 8, 7,
  2, 9, 11, 2, 7, 0, 3, 10, 5, 2, 2, 3, 11, 3, 1, 2, 0, 7, 1, 2, 4, 9, 8, 5, 7, 10, 5, 4, 4, 6, 11, 6,
  5, 1, 3, 5, 1, 0, 8, 1, 5, 4, 0, 7, 4, 5, 6, 1, 8, 4, 3, 10, 8, 8, 3, 2, 8, 4, 1, 6, 5, 6, 3, 4,
  4, 1, 10, 10, 4, 3, 5, 10, 2, 3, 10, 6, 3, 10, 1, 8, 3, 2, 11, 11, 11, 4, 10, 5, 2, 9, 4, 6, 7, 3, 2, 9,
  11, 8, 8, 2, 8, 10, 7, 10, 5, 9, 5, 11, 11, 7, 4, 9, 9, 10, 3, 1, 7, 2, 0, 2, 7, 5, 8, 4, 10, 5, 4, 8,
  2, 6, 1, 0, 11, 10, 2, 1, 10, 6, 0, 0, 11, 11, 6, 1, 9, 3, 1, 7, 9, 2, 11, 11, 1, 0, 10, 7, 1, 7, 10, 1,
  4, 0, 0, 8, 7, 1, 2, 9, 7, 4, 6, 2, 6, 8, 1, 9, 6, 6, 7, 5, 0, 0, 3, 9, 8, 3, 6, 6, 11, 1, 0, 0,
  7, 0, 9, 11, 10, 8, 3, 7, 9, 8, 0, 5, 2, 9, 7, 1, 6, 4, 7, 9, 5, 9, 8, 3, 5, 0, 5, 10, 7, 9, 6, 4,
  7, 8, 10, 11, 0, 10, 5, 9, 9, 6, 11, 11, 5, 3, 11, 0, 9, 1, 1, 8, 7, 5, 8, 7, 9, 4, 7, 8, 11, 8, 4, 8,
  10, 5, 7, 6, 11, 0, 11, 6, 7, 2, 9, 7, 3, 8, 5, 10, 6, 3, 5, 6, 6, 9, 6, 9, 7, 9, 5, 8, 4, 6, 8, 6,
  1, 9, 8, 1, 1, 8, 0, 9, 1, 6, 4, 11, 0, 9, 2, 9, 8, 4, 7, 2, 4, 6, 8, 6, 4, 4, 7, 6, 7, 10, 3, 0,
  4, 9, 2, 10, 6, 11, 5, 10, 6, 3, 6, 9, 8, 2, 5, 4, 8, 9, 11, 3, 8, 0, 10, 1, 6, 7, 6, 10, 8, 7, 10, 5,
  7, 8, 8, 2, 6, 10, 3, 6, 7, 9, 5, 11, 7, 11, 6, 9, 1, 6, 7, 7, 3, 2, 6, 9, 8, 1, 0, 8, 2, 9, 0, 8,
  10, 6, 1, 4, 11, 2, 2, 1, 9, 2, 0, 6, 8, 3, 2, 1, 1, 3, 1, 11, 9, 9, 8, 11, 1, 0, 6, 8, 5, 7, 10, 7,
  8, 4, 6, 0, 3, 9, 2, 7, 8, 4, 6, 9, 10, 6, 7, 7, 9, 2, 3, 7, 8, 8, 3, 7, 0, 3, 9, 2, 7, 7, 6, 4 };
static const CyListU8 cyn_plain_list = { { CY_T_LIST_U8, 0 }, (u8*)cyn_plain_, (void*)772, (void*)772 };
static inline CyListU8* cyn_plain(void) { return (CyListU8*)&cyn_plain_list; }

/* kind: 2 and 3 simplex, 12 and 13 gradient noise. The points are (x[k * dx], y[k * dy], z[k * dz]) for k < n: a distance of 0 repeats one number. */
#ifdef CYX_PICK
CY_ONE int cyn_vbmi;
#endif
static void cyn_line(i64 kind, const void* table, const void* x, i64 xi, i64 dx, const void* y, i64 yi, i64 dy, const void* z, i64 zi, i64 dz, i64 n,
                     i64 octaves, f32 persistence, f32 lacunarity, f32 base, i64 rx, i64 ry, i64 rz, const void* out, i64 at) {
  cyn_job j = { (const u8*)cyx_at(table), CYX_F(x, xi), CYX_F(y, yi), CYX_F(z, zi), dx, dy, dz, n, octaves, persistence, lacunarity, base, { rx, ry, rz }, CYX_F(out, at) };
#ifdef CYX_PICK
  if (!cyn_vbmi) cyn_vbmi = __builtin_cpu_supports("avx512vbmi") ? 1 : 2;
  i64 w = cyx_width();
  if (w == 64 && cyn_vbmi == 2) w = 32;
  if (w == 64) cyn_run_64(kind, &j); else if (w == 32) cyn_run_32(kind, &j); else cyn_run_16(kind, &j);
#else
  cyn_run(kind, &j);
#endif
}
#endif

#else /* BODY */
#ifndef CYN_JOB
#define CYN_JOB
/* table: 256 numbers of the permutation, the same % 12, and their gradients for pnoise (0..11); 4 more bytes for reading 4 at a time */
typedef struct { const u8* table; const f32 *x, *y, *z; i64 dx, dy, dz, n, octaves; f32 persistence, lacunarity, base; i64 repeat[3]; f32* out; } cyn_job;
#define cyn_floor CYX_NAME(cyn_floor)
#define cyn_look CYX_NAME(cyn_look)
#define cyn_grad CYX_NAME(cyn_grad)
#define cyn_tables CYX_NAME(cyn_tables)
#define cyn_simplex2 CYX_NAME(cyn_simplex2)
#define cyn_simplex3 CYX_NAME(cyn_simplex3)
#define cyn_corner CYX_NAME(cyn_corner)
#define cyn_wrap CYX_NAME(cyn_wrap)
#define cyn_fade CYX_NAME(cyn_fade)
#define cyn_mix CYX_NAME(cyn_mix)
#define cyn_perlin2 CYX_NAME(cyn_perlin2)
#define cyn_perlin3 CYX_NAME(cyn_perlin3)
#define cyn_sum CYX_NAME(cyn_sum)
#define cyn_run CYX_NAME(cyn_run)
#endif

CYX_IN cyx_f cyn_floor(cyx_f x) { cyx_f t = cyx_float(__builtin_convertvector(x, cyx_i)); return t - (cyx_f)((t > x) & (cyx_i)cyx_set(1.0f)); }
/* t[i & 255] for a table of 256 bytes */
#if CYX_W == 64
typedef struct { __m512i a, b, c, d; } cyn_tables;
#define CYN_TABLE(t) { _mm512_loadu_si512(t), _mm512_loadu_si512((t) + 64), _mm512_loadu_si512((t) + 128), _mm512_loadu_si512((t) + 192) }
CYX_IN cyx_i cyn_look(const cyn_tables* t, cyx_i i) {
  __m512i k = (__m512i)i;
  __mmask64 low = 0x1111111111111111ull, high = _mm512_movepi8_mask(k) & low; /* the lowest byte of every lane; its bit 7 tells the half */
  return (cyx_i)_mm512_or_si512(_mm512_maskz_permutex2var_epi8(low & ~high, t->a, k, t->b), _mm512_maskz_permutex2var_epi8(high, t->c, k, t->d));
}
#else
typedef struct { const u8* a; } cyn_tables;
#define CYN_TABLE(t) { t }
CYX_IN cyx_i cyn_look(const cyn_tables* t, cyx_i i) {
#if CYX_W == 32
  return (cyx_i)_mm256_i32gather_epi32((const int*)(const void*)t->a, (__m256i)(i & 255), 1) & 255;
#else
  cyx_i r = {0};
  for (int l = 0; l < CYX_L; l++) r[l] = t->a[i[l] & 255];
  return r;
#endif
}
#endif
/* The product of (x, y, z) with one of the twelve directions (+-1, +-1, 0), (+-1, 0, +-1), (0, +-1, +-1) */
CYX_IN cyx_f cyn_grad(cyx_i g, cyx_f x, cyx_f y, cyx_f z) {
  cyx_i u = cyx_pick(g < 8, (cyx_i)x, (cyx_i)y), v = cyx_pick(g < 4, (cyx_i)y, (cyx_i)z);
  return (cyx_f)(u ^ (cyx_i)((cyx_u)g << 31)) + (cyx_f)(v ^ (cyx_i)((cyx_u)(g & 2) << 30));
}

/* ------------------------------------------------------------------ simplex noise */

CYX_IN cyx_f cyn_corner(cyx_f f, cyx_f d) { return (cyx_f)((f > 0.0f) & (cyx_i)(f * f * f * f * d)); }
CYX_IN cyx_f cyn_simplex2(const cyn_tables* p, cyx_f x, cyx_f y) {
  const f32 F2 = 0.3660254037844386f, G2 = 0.21132486540518713f;
  cyx_f s = (x + y) * F2, i = cyn_floor(x + s), j = cyn_floor(y + s), t = (i + j) * G2;
  cyx_f x0 = x - (i - t), y0 = y - (j - t);
  cyx_i right = x0 > y0, one = cyx_seti(1), i1 = right & one, j1 = ~right & one;
  cyx_f x1 = x0 - cyx_float(i1) + G2, y1 = y0 - cyx_float(j1) + G2, x2 = x0 + G2 * 2.0f - 1.0f, y2 = y0 + G2 * 2.0f - 1.0f, z = {0};
  cyx_i I = __builtin_convertvector(i, cyx_i), J = __builtin_convertvector(j, cyx_i);
  cyx_i g0 = cyn_look(p + 1, I + cyn_look(p, J)), g1 = cyn_look(p + 1, I + i1 + cyn_look(p, J + j1)), g2 = cyn_look(p + 1, I + 1 + cyn_look(p, J + 1));
  return (cyn_corner(0.5f - x0 * x0 - y0 * y0, cyn_grad(g0, x0, y0, z)) + cyn_corner(0.5f - x1 * x1 - y1 * y1, cyn_grad(g1, x1, y1, z)) +
          cyn_corner(0.5f - x2 * x2 - y2 * y2, cyn_grad(g2, x2, y2, z))) * 70.0f;
}
CYX_IN cyx_f cyn_simplex3(const cyn_tables* p, cyx_f x, cyx_f y, cyx_f z) {
  const f32 F3 = 1.0f / 3.0f, G3 = 1.0f / 6.0f;
  cyx_f s = (x + y + z) * F3, i = cyn_floor(x + s), j = cyn_floor(y + s), k = cyn_floor(z + s), t = (i + j + k) * G3;
  cyx_f x0 = x - (i - t), y0 = y - (j - t), z0 = z - (k - t);
  /* the cube falls into six tetrahedra by the order of x0, y0, z0: the largest is stepped along first, the smallest last */
  cyx_i xy = x0 >= y0, yz = y0 >= z0, xz = x0 >= z0, one = cyx_seti(1);
  cyx_i i1 = xy & xz & one, j1 = ~xy & yz & one, k1 = ~xz & ~yz & one;
  cyx_i i2 = (xy | xz) & one, j2 = (~xy | yz) & one, k2 = (~xz | ~yz) & one;
  cyx_f x1 = x0 - cyx_float(i1) + G3, y1 = y0 - cyx_float(j1) + G3, z1 = z0 - cyx_float(k1) + G3;
  cyx_f x2 = x0 - cyx_float(i2) + 2.0f * G3, y2 = y0 - cyx_float(j2) + 2.0f * G3, z2 = z0 - cyx_float(k2) + 2.0f * G3;
  cyx_f x3 = x0 - 1.0f + 3.0f * G3, y3 = y0 - 1.0f + 3.0f * G3, z3 = z0 - 1.0f + 3.0f * G3;
  cyx_i I = __builtin_convertvector(i, cyx_i), J = __builtin_convertvector(j, cyx_i), K = __builtin_convertvector(k, cyx_i);
  cyx_i g0 = cyn_look(p + 1, I + cyn_look(p, J + cyn_look(p, K))), g1 = cyn_look(p + 1, I + i1 + cyn_look(p, J + j1 + cyn_look(p, K + k1)));
  cyx_i g2 = cyn_look(p + 1, I + i2 + cyn_look(p, J + j2 + cyn_look(p, K + k2))), g3 = cyn_look(p + 1, I + 1 + cyn_look(p, J + 1 + cyn_look(p, K + 1)));
#define CYN_CORNER(n) cyn_corner(0.6f - (x##n * x##n + y##n * y##n + z##n * z##n), cyn_grad(g##n, x##n, y##n, z##n))
  return (CYN_CORNER(0) + CYN_CORNER(1) + CYN_CORNER(2) + CYN_CORNER(3)) * 32.0f;
#undef CYN_CORNER
}

/* ------------------------------------------------------------------ gradient noise on a grid of cubes */

/* i mod r, never negative; exact below 2^23 */
CYX_IN cyx_i cyn_wrap(cyx_i i, i64 r) {
  if (!(r & 255)) return i;
  cyx_i m = i - __builtin_convertvector(cyx_float(i) / (f32)r, cyx_i) * (i32)r;
  m += (m < 0) & (i32)r;
  return m - ((m >= (i32)r) & (i32)r);
}
CYX_IN cyx_f cyn_fade(cyx_f x) { return x * x * x * (x * (x * 6.0f - 15.0f) + 10.0f); }
CYX_IN cyx_f cyn_mix(cyx_f t, cyx_f a, cyx_f b) { return a + t * (b - a); }
CYX_IN cyx_f cyn_perlin2(const cyn_tables* p, cyx_f x, cyx_f y, const i64* r, i32 base) {
  cyx_f fi = cyn_floor(x), fj = cyn_floor(y), none = {0};
  cyx_i i = cyn_wrap(__builtin_convertvector(fi, cyx_i), r[0]), j = cyn_wrap(__builtin_convertvector(fj, cyx_i), r[1]), ii = cyn_wrap(i + 1, r[0]) + base, jj = cyn_wrap(j + 1, r[1]) + base;
  i += base; j += base; x -= fi; y -= fj;
  cyx_f u = cyn_fade(x), v = cyn_fade(y);
  cyx_i A = cyn_look(p, i), B = cyn_look(p, ii);
#define CYN_G(H, j, dx, dy) cyn_grad(cyn_look(p + 2, cyn_look(p, H + j)), x - dx, y - dy, none)
  return cyn_mix(v, cyn_mix(u, CYN_G(A, j, 0.0f, 0.0f), CYN_G(B, j, 1.0f, 0.0f)), cyn_mix(u, CYN_G(A, jj, 0.0f, 1.0f), CYN_G(B, jj, 1.0f, 1.0f)));
#undef CYN_G
}
CYX_IN cyx_f cyn_perlin3(const cyn_tables* p, cyx_f x, cyx_f y, cyx_f z, const i64* r, i32 base) {
  cyx_f fi = cyn_floor(x), fj = cyn_floor(y), fk = cyn_floor(z);
  cyx_i i = cyn_wrap(__builtin_convertvector(fi, cyx_i), r[0]), j = cyn_wrap(__builtin_convertvector(fj, cyx_i), r[1]), k = cyn_wrap(__builtin_convertvector(fk, cyx_i), r[2]);
  cyx_i ii = cyn_wrap(i + 1, r[0]) + base, jj = cyn_wrap(j + 1, r[1]) + base, kk = cyn_wrap(k + 1, r[2]) + base;
  i += base; j += base; k += base; x -= fi; y -= fj; z -= fk;
  cyx_f u = cyn_fade(x), v = cyn_fade(y), w = cyn_fade(z);
  cyx_i A = cyn_look(p, i), B = cyn_look(p, ii), AA = cyn_look(p, A + j), AB = cyn_look(p, A + jj), BA = cyn_look(p, B + j), BB = cyn_look(p, B + jj);
#define CYN_G(H, k, dx, dy, dz) cyn_grad(cyn_look(p + 2, H + k), x - dx, y - dy, z - dz)
#define CYN_FACE(k, dz) cyn_mix(v, cyn_mix(u, CYN_G(AA, k, 0.0f, 0.0f, dz), CYN_G(BA, k, 1.0f, 0.0f, dz)), cyn_mix(u, CYN_G(AB, k, 0.0f, 1.0f, dz), CYN_G(BB, k, 1.0f, 1.0f, dz)))
  return cyn_mix(w, CYN_FACE(k, 0.0f), CYN_FACE(kk, 1.0f));
#undef CYN_FACE
#undef CYN_G
}

/* ------------------------------------------------------------------ sums of octaves along a line */

CYX_IN void cyn_sum(i64 kind, const cyn_job* j) {
  const cyn_tables p[3] = { CYN_TABLE(j->table), CYN_TABLE(j->table + 256), CYN_TABLE(j->table + 512) };
  f32 u[3][CYX_L] = {{0}};
  for (i64 k = 0; k < j->n; k += CYX_L) {
    i64 rest = j->n - k;
    const f32 *px = j->x + k * j->dx, *py = j->y + k * j->dy, *pz = j->z + k * j->dz;
    if (rest < CYX_L) { /* the last points go through a buffer */
      if (j->dx) px = memcpy(u[0], px, (size_t)rest * 4);
      if (j->dy) py = memcpy(u[1], py, (size_t)rest * 4);
      if (j->dz && (kind == 3 || kind == 13)) pz = memcpy(u[2], pz, (size_t)rest * 4);
    }
    cyx_f x = j->dx ? cyx_load(px) : cyx_set(*px), y = j->dy ? cyx_load(py) : cyx_set(*py), z = {0}, total = {0};
    if (kind == 3 || kind == 13) z = j->dz ? cyx_load(pz) : cyx_set(*pz);
    f32 freq = 1.0f, amp = 1.0f, most = 0.0f, b = j->base;
    for (i64 o = 0; o < j->octaves; o++) {
      cyx_f v;
      if (kind == 2) v = cyn_simplex2(p, x * freq + b, y * freq + b);
      else if (kind == 3) v = cyn_simplex3(p, x * freq + b, y * freq + b, z * freq + b);
      else {
        i64 r[3];
        for (int c = 0; c < 3; c++) { f64 q = (f64)j->repeat[c] * (f64)freq; r[c] = q >= 1 && q < 2147483648.0 ? (i64)q : 256; }
        v = kind == 12 ? cyn_perlin2(p, x * freq, y * freq, r, (i32)b) : cyn_perlin3(p, x * freq, y * freq, z * freq, r, (i32)b);
      }
      total += v * amp;
      most += amp;
      freq *= j->lacunarity;
      amp *= j->persistence;
    }
    total /= most;
    if (rest < CYX_L) memcpy(j->out + k, &total, (size_t)rest * 4); else cyx_store(j->out + k, total);
  }
}
static __attribute__((noinline)) void cyn_run(i64 kind, const cyn_job* j) {
  if (kind == 2) cyn_sum(2, j);
  else if (kind == 3) cyn_sum(3, j);
  else if (kind == 12) cyn_sum(12, j);
  else cyn_sum(13, j);
}
#undef CYN_TABLE
#endif
