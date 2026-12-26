/* For the code that fetches memory ahead of time (compiler/src/cgen/ahead.rs and quiet.rs) */
#ifndef CYPRA_AHEAD_H
#define CYPRA_AHEAD_H

/* Arithmetic that cannot fail. The results may be wrong where the program would raise an exception. */
CY_INLINE i64 cy_ahead_div(i64 a, i64 b) { return (u64)b + 1 < 2 ? 0 : cy_floordiv(a, b, NULL); }
CY_INLINE i64 cy_ahead_mod(i64 a, i64 b) { return (u64)b + 1 < 2 ? 0 : cy_mod(a, b, NULL); }
CY_INLINE u64 cy_ahead_udiv(u64 a, u64 b) { return b ? a / b : 0; }
CY_INLINE u64 cy_ahead_umod(u64 a, u64 b) { return b ? a % b : 0; }
/* The same with a reciprocal, see bg_inv in gen.h */
CY_INLINE i64 cy_ahead_div_by(i64 a, i64 b, BgInv v) { return (u64)a < v.lim && !BG_KNOWN(b) ? (i64)bg_upper(v.m, (u64)a) : cy_ahead_div(a, b); }
CY_INLINE i64 cy_ahead_mod_by(i64 a, i64 b, BgInv v) { return (u64)a < v.lim && !BG_KNOWN(b) ? (i64)((u64)a - bg_upper(v.m, (u64)a) * (u64)b) : cy_ahead_mod(a, b); }
CY_INLINE u64 cy_ahead_udiv_by(u64 a, u64 b, BgInv v) { return a < v.lim && !BG_KNOWN(b) ? bg_upper(v.m, a) : cy_ahead_udiv(a, b); }
CY_INLINE u64 cy_ahead_umod_by(u64 a, u64 b, BgInv v) { return a < v.lim && !BG_KNOWN(b) ? a - bg_upper(v.m, a) * b : cy_ahead_umod(a, b); }
CY_INLINE i64 cy_ahead_int(f64 v) { return v > -9e18 && v < 9e18 ? (i64)v : 0; }

/* s[lo:hi] when it has up to 15 bytes and comes from the inside of a long ASCII text, otherwise no text */
CY_INLINE CyS cy_ahead_slice(CyS s, i64 lo, i64 hi) {
  const u64 size = s.b & CY_S_SIZE;
  if (s.b & ((u64)1 << 63 | CY_S_MANY << 36) || size < 16 || (u64)hi - (u64)lo > 15 || (u64)lo > size - 16) return CY_S_NONE;
  return bg_str_slice(s, lo, hi, 3, NULL);
}

static const i64 cy_no_mask CY_UNUSED = 0; /* in place of the size of a table that is not there */

/* The size of the last level of the cache, at least 4 MB and at most 32, found when it is asked for (os.c): loops leave a table alone that takes only
   a part of it. */
extern i64 cy_cache_bytes;
i64 cy_find_cache(void);
CY_INLINE i64 cy_cache(void) {
  const i64 n = __atomic_load_n(&cy_cache_bytes, __ATOMIC_RELAXED);
  return CY_LIKELY(n) ? n : cy_find_cache();
}

/* With CYPRA_AHEAD=always, for tests: what the code takes for an object is one. */
#define CY_AHEAD_CHECK(p) do { const u32 t_ = ((const CyObj*)(p))->tid; if (t_ == 0 || t_ >= cy_type_count) __builtin_trap(); } while (0)
#endif
