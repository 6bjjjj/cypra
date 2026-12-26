/* The loops of the module `bigint`. A number is a list[u32], the lowest digit first; here two of them are taken at once as a digit of 64 bits,
   so that a product needs a quarter of the steps. Digits are read and written by address, which may be odd multiples of four. */
#ifndef CYPRA_BIGINT_H
#define CYPRA_BIGINT_H
#include "cypra.h"
#include "textarg.h"
#include <stdlib.h>
#include <string.h>
typedef unsigned __int128 cyn_wide;
typedef u32 __attribute__((may_alias)) cyn_half;
typedef u64 __attribute__((may_alias, aligned(4))) cyn_digit; /* two halves of a list where they stand */
#define CYN_HALVES(l) ((cyn_half*)((const CyaAny*)(l))->data)
#define CYN_STACK 200 /* digits that a function keeps on its own stack */
#define CYN_KARATSUBA 28

typedef struct CynRoom { u64* p; u64 own[CYN_STACK]; } CynRoom;
static u64* cyn_room(CynRoom* r, i64 n) {
  r->p = n <= CYN_STACK ? r->own : malloc((size_t)n * 8);
  if (!r->p) cy_raise(CY_E_MEMORY, NULL, "out of memory for a big number");
  return r->p;
}
static void cyn_leave(CynRoom* r) { if (r->p != r->own) free(r->p); }
/* n halves as (n + 1) / 2 digits, and back */
static i64 cyn_load(u64* d, const cyn_half* s, i64 n) {
  const i64 k = (n + 1) / 2;
  if (n & 1) d[k - 1] = 0;
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  memcpy(d, s, (size_t)n * 4);
#else
  for (i64 i = 0; i < n / 2; i++) d[i] = (u64)s[2 * i + 1] << 32 | s[2 * i];
  if (n & 1) d[k - 1] = s[n - 1];
#endif
  return k;
}
static void cyn_store(cyn_half* d, const u64* s, i64 n) {
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  memcpy(d, s, (size_t)n * 4);
#else
  for (i64 i = 0; i < n; i++) d[i] = (u32)(s[i / 2] >> 32 * (i & 1));
#endif
}

static inline u64 cyn_add_n(u64* r, const u64* a, const u64* b, i64 n) {
  u64 c = 0;
  for (i64 i = 0; i < n; i++) { const u64 x = a[i] + b[i], y = x + c; c = (x < a[i]) | (y < x); r[i] = y; }
  return c;
}
static inline u64 cyn_sub_n(u64* r, const u64* a, const u64* b, i64 n) {
  u64 c = 0;
  for (i64 i = 0; i < n; i++) { const u64 x = a[i] - b[i], y = x - c; c = (a[i] < b[i]) | (x < c); r[i] = y; }
  return c;
}
static inline u64 cyn_add_1(u64* r, i64 n, u64 c) { for (i64 i = 0; c && i < n; i++) { r[i] += c; c = r[i] < c; } return c; }
static inline u64 cyn_sub_1(u64* r, i64 n, u64 c) { for (i64 i = 0; c && i < n; i++) { const u64 x = r[i]; r[i] = x - c; c = x < c; } return c; }
/* r += a * m, returns what is carried */
static u64 cyn_addmul(cyn_digit* r, const cyn_digit* a, i64 n, u64 m) {
  u64 c = 0;
  for (i64 i = 0; i < n; i++) { const cyn_wide t = (cyn_wide)a[i] * m + r[i] + c; r[i] = (u64)t; c = (u64)(t >> 64); }
  return c;
}
static u64 cyn_submul(u64* r, const cyn_digit* a, i64 n, u64 m) {
  u64 c = 0;
  for (i64 i = 0; i < n; i++) { const cyn_wide t = (cyn_wide)a[i] * m + c; const u64 lo = (u64)t; c = (u64)(t >> 64) + (r[i] < lo); r[i] -= lo; }
  return c;
}
static void cyn_mul_base(cyn_digit* r, const cyn_digit* a, i64 na, const cyn_digit* b, i64 nb) {
  u64 c = 0;
  for (i64 i = 0; i < na; i++) { const cyn_wide t = (cyn_wide)a[i] * b[0] + c; r[i] = (u64)t; c = (u64)(t >> 64); }
  r[na] = c;
  for (i64 j = 1; j < nb; j++) r[na + j] = cyn_addmul(r + j, a, na, b[j]);
}
/* |a - b| for na >= nb; was a smaller? */
static bool cyn_apart(u64* r, const u64* a, i64 na, const u64* b, i64 nb) {
  i64 i = na;
  while (i > nb && !a[i - 1]) i--;
  bool less = i <= nb;
  if (less) { while (i > 0 && a[i - 1] == b[i - 1]) i--; less = i > 0 && a[i - 1] < b[i - 1]; }
  if (less) { cyn_sub_n(r, b, a, nb); memset(r + nb, 0, (size_t)(na - nb) * 8); return true; }
  const u64 c = cyn_sub_n(r, a, b, nb);
  memcpy(r + nb, a + nb, (size_t)(na - nb) * 8);
  cyn_sub_1(r + nb, na - nb, c);
  return false;
}
/* r[0 .. na + nb) = a * b for na >= nb >= 1, s: room for 4 na + 64 digits */
static void cyn_mul_any(u64* r, const u64* a, i64 na, const u64* b, i64 nb, u64* s) {
  if (nb < CYN_KARATSUBA) { cyn_mul_base(r, a, na, b, nb); return; }
  const i64 h = (na + 1) / 2;
  if (nb <= h) { /* a in pieces as long as b */
    memset(r, 0, (size_t)(na + nb) * 8);
    for (i64 i = 0; i < na; i += nb) {
      const i64 k = na - i < nb ? na - i : nb;
      if (k == nb) cyn_mul_any(s, a + i, k, b, nb, s + 2 * nb); else cyn_mul_any(s, b, nb, a + i, k, s + 2 * nb);
      cyn_add_1(r + i + k + nb, na - i - k, cyn_add_n(r + i, r + i, s, k + nb));
    }
    return;
  }
  /* (a1 B + a0)(b1 B + b0) = a1 b1 B^2 + (a0 b0 + a1 b1 - (a0 - a1)(b0 - b1)) B + a0 b0 */
  const bool x = cyn_apart(r, a, h, a + h, na - h), y = cyn_apart(r + h, b, h, b + h, nb - h);
  cyn_mul_any(s, r, h, r + h, h, s + 2 * h);
  cyn_mul_any(r, a, h, b, h, s + 2 * h);
  if (na - h >= nb - h) cyn_mul_any(r + 2 * h, a + h, na - h, b + h, nb - h, s + 2 * h);
  u64* t = s + 2 * h;
  const i64 top = na + nb - 2 * h;
  u64 c = cyn_add_n(t, r, r + 2 * h, top);
  memcpy(t + top, r + top, (size_t)(2 * h - top) * 8);
  c = cyn_add_1(t + top, 2 * h - top, c);
  if (x == y) c -= cyn_sub_n(t, t, s, 2 * h); else c += cyn_add_n(t, t, s, 2 * h);
  c += cyn_add_n(r + h, r + h, t, na + nb - h < 2 * h ? na + nb - h : 2 * h);
  cyn_add_1(r + 3 * h, na + nb - 3 * h, c);
}
/* r = a * b; r is another list with as many halves as both together, neither is empty */
CYA_FN void cyn_mul(const void* r, const void* a, const void* b) {
  if (CYA_LEN(a) < CYA_LEN(b)) { const void* t = a; a = b; b = t; }
  const i64 na = CYA_LEN(a), nb = CYA_LEN(b), ka = (na + 1) / 2, kb = (nb + 1) / 2;
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  if (kb == 1) { /* by a small number: one pass over the list as it stands */
    const cyn_half *x = CYN_HALVES(a), *y = CYN_HALVES(b);
    cyn_half* z = CYN_HALVES(r);
    const u64 m = nb == 2 ? (u64)y[1] << 32 | y[0] : y[0];
    u64 c = 0;
    i64 i = 0;
    for (; i + 2 <= na; i += 2) {
      u64 d; memcpy(&d, x + i, 8);
      const cyn_wide t = (cyn_wide)d * m + c;
      d = (u64)t; c = (u64)(t >> 64);
      memcpy(z + i, &d, 8);
    }
    cyn_wide rest = c;
    if (i < na) rest += (cyn_wide)x[i] * m;
    for (; i < na + nb; i++) { z[i] = (u32)rest; rest >>= 32; }
    return;
  }
  if (!((na | nb) & 1) && kb < CYN_KARATSUBA) { cyn_mul_base((cyn_digit*)CYN_HALVES(r), (const cyn_digit*)CYN_HALVES(a), ka, (const cyn_digit*)CYN_HALVES(b), kb); return; }
#endif
  CynRoom room;
  u64* x = cyn_room(&room, 2 * (ka + kb) + (kb < CYN_KARATSUBA ? 0 : 6 * ka + 256)), *y = x + ka, *z = y + kb;
  cyn_load(x, CYN_HALVES(a), na); cyn_load(y, CYN_HALVES(b), nb);
  cyn_mul_any(z, x, ka, y, kb, z + ka + kb);
  cyn_store(CYN_HALVES(r), z, na + nb);
  cyn_leave(&room);
}

/* floor((2^128 - 1) / d) - 2^64 for d with its highest bit set, and with it the division of two digits u1 u0 by d for u1 < d (Moeller, Granlund) */
static inline u64 cyn_invert(u64 d) { return (u64)(((cyn_wide)~d << 64 | ~(u64)0) / d); }
static inline u64 cyn_div_1(u64 u1, u64 u0, u64 d, u64 v, u64* r) {
  const cyn_wide q = (cyn_wide)v * u1 + ((cyn_wide)u1 << 64 | u0);
  u64 q1 = (u64)(q >> 64) + 1, x = u0 - q1 * d;
  if (x > (u64)q) { q1--; x += d; }
  if (__builtin_expect(x >= d, 0)) { q1++; x -= d; }
  *r = x;
  return q1;
}
/* u[0 .. nu] by v[0 .. n), n >= 2, the highest bit of v is set, the top digits of u are smaller than v: the quotient into q[0 .. nu - n], the
   remainder stays in u[0 .. n) (Knuth's algorithm D) */
static void cyn_divide(u64* q, u64* u, i64 nu, const u64* v, i64 n) {
  const u64 d = v[n - 1], d2 = v[n - 2], inv = cyn_invert(d);
  for (i64 j = nu - n; j >= 0; j--) {
    const u64 top = u[j + n];
    u64 g, rest;
    bool sure = false;
    if (top >= d) { g = ~(u64)0; rest = u[j + n - 1] + d; sure = rest < d; }
    else g = cyn_div_1(top, u[j + n - 1], d, inv, &rest);
    while (!sure && (cyn_wide)g * d2 > ((cyn_wide)rest << 64 | u[j + n - 2])) { g--; rest += d; sure = rest < d; }
    const u64 c = cyn_submul(u + j, v, n, g);
    u[j + n] = top - c;
    if (__builtin_expect(top < c, 0)) { g--; u[j + n] += cyn_add_n(u + j, u + j, v, n); }
    if (q) q[j] = g;
  }
}
/* a = q * b + r for a list q of len(a) - len(b) + 2 halves, or none of it when `q` is empty, and r as long as b. b is not 0, its last half is not 0. */
CYA_FN void cyn_divmod(const void* q, const void* r, const void* a, const void* b) {
  const i64 na = CYA_LEN(a), nb = CYA_LEN(b), n = (nb + 1) / 2, nu = (na + 1) / 2 > n ? (na + 1) / 2 : n;
  CynRoom room;
  u64* u = cyn_room(&room, nu + 1 + n + nu - n + 1 + 1), *v = u + nu + 1, *z = v + n;
  memset(u, 0, (size_t)(nu + 1) * 8);
  cyn_load(u, CYN_HALVES(a), na); cyn_load(v, CYN_HALVES(b), nb);
  const int s = __builtin_clzll(v[n - 1]);
  if (s) {
    for (i64 i = n - 1; i > 0; i--) v[i] = v[i] << s | v[i - 1] >> (64 - s);
    v[0] <<= s;
    for (i64 i = nu; i > 0; i--) u[i] = u[i] << s | u[i - 1] >> (64 - s);
    u[0] <<= s;
  }
  if (n == 1) {
    const u64 d = v[0], inv = cyn_invert(d);
    u64 rest = u[nu];
    for (i64 i = nu - 1; i >= 0; i--) z[i] = cyn_div_1(rest, u[i], d, inv, &rest);
    u[0] = rest;
  } else cyn_divide(z, u, nu, v, n);
  if (s) { for (i64 i = 0; i < n - 1; i++) u[i] = u[i] >> s | u[i + 1] << (64 - s); u[n - 1] >>= s; }
  cyn_store(CYN_HALVES(r), u, nb);
  const i64 nq = CYA_LEN(q);
  if (nq) {
    z[nu - n + 1] = 0;
    const i64 have = 2 * (nu - n + 1);
    if (nq > have) memset(CYN_HALVES(q) + have, 0, (size_t)(nq - have) * 4);
    cyn_store(CYN_HALVES(q), z, nq < have ? nq : have);
  }
  cyn_leave(&room);
}

/* r = a + b, one half longer than the longer one; r = a - b for a >= b, as long as a */
CYA_FN void cyn_add(const void* r, const void* a, const void* b) {
  if (CYA_LEN(a) < CYA_LEN(b)) { const void* t = a; a = b; b = t; }
  const i64 na = CYA_LEN(a), nb = CYA_LEN(b);
  const cyn_half *x = CYN_HALVES(a), *y = CYN_HALVES(b);
  cyn_half* z = CYN_HALVES(r);
  i64 i = 0;
  u64 c = 0;
  for (; i + 2 <= nb; i += 2) {
    u64 p, q; memcpy(&p, x + i, 8); memcpy(&q, y + i, 8);
    const u64 s = p + q, t = s + c;
    c = (s < p) | (t < s);
    memcpy(z + i, &t, 8);
  }
  for (; i < na; i++) { const u64 t = (u64)x[i] + (i < nb ? y[i] : 0) + c; z[i] = (u32)t; c = t >> 32; }
  z[na] = (u32)c;
}
CYA_FN void cyn_sub(const void* r, const void* a, const void* b) {
  const i64 na = CYA_LEN(a), nb = CYA_LEN(b);
  const cyn_half *x = CYN_HALVES(a), *y = CYN_HALVES(b);
  cyn_half* z = CYN_HALVES(r);
  i64 i = 0;
  u64 c = 0;
  for (; i + 2 <= nb; i += 2) {
    u64 p, q; memcpy(&p, x + i, 8); memcpy(&q, y + i, 8);
    const u64 s = p - q, t = s - c;
    c = (p < q) | (s < c);
    memcpy(z + i, &t, 8);
  }
  for (; i < na; i++) { const u64 t = (u64)x[i] - (i < nb ? y[i] : 0) - c; z[i] = (u32)t; c = t >> 63; }
}

/* The decimal digits of m, so that the last one is out[end - 1]; in front of the first one the bytes stay as they are */
CYA_FN void cyn_digits(const void* m, const void* out, i64 end) {
  static const u64 P = 10000000000000000000ull; /* 10^19, its highest bit is set */
  const u64 inv = cyn_invert(P);
  u8* o = CYA_BYTES(out);
  CynRoom room;
  u64* d = cyn_room(&room, (CYA_LEN(m) + 1) / 2 + 1);
  i64 n = cyn_load(d, CYN_HALVES(m), CYA_LEN(m));
  while (n > 0 && !d[n - 1]) n--;
  while (n > 0) {
    u64 rest = 0;
    if (d[n - 1] < P) { rest = d[n - 1]; n--; }
    for (i64 i = n - 1; i >= 0; i--) d[i] = cyn_div_1(rest, d[i], P, inv, &rest);
    while (n > 0 && !d[n - 1]) n--;
    for (int k = 0; k < 19 && (n || rest); k++) { o[--end] = (u8)('0' + rest % 10); rest /= 10; }
  }
  cyn_leave(&room);
}
/* The number with the digits d[a .. b), values 0 to 9, in the first halves of m, which has room; returns how many it needs */
CYA_FN i64 cyn_read(const void* m, const void* digits, i64 a, i64 b) {
  static const u64 P[20] = { 1ull, 10ull, 100ull, 1000ull, 10000ull, 100000ull, 1000000ull, 10000000ull, 100000000ull, 1000000000ull, 10000000000ull,
    100000000000ull, 1000000000000ull, 10000000000000ull, 100000000000000ull, 1000000000000000ull, 10000000000000000ull, 100000000000000000ull,
    1000000000000000000ull, 10000000000000000000ull };
  const u8* d = CYA_BYTES(digits);
  CynRoom room;
  u64* x = cyn_room(&room, (b - a) / 19 + 2);
  i64 n = 0;
  while (a < b) {
    const i64 k = (b - a) % 19 ? (b - a) % 19 : 19;
    u64 c = 0;
    for (i64 i = 0; i < k; i++) c = c * 10 + d[a + i];
    a += k;
    for (i64 i = 0; i < n; i++) { const cyn_wide t = (cyn_wide)x[i] * P[k] + c; x[i] = (u64)t; c = (u64)(t >> 64); }
    if (c) x[n++] = c;
  }
  i64 r = 2 * n;
  if (n && !(x[n - 1] >> 32)) r--;
  cyn_store(CYN_HALVES(m), x, r);
  cyn_leave(&room);
  return r;
}
#endif
