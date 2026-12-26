/* Stable sorting: S_sort(data, keys, n, reverse) reorders data by a parallel array of keys.
   Parameters: S (prefix), T, K, K_LT(a, b), SK_HASPTR, SK_TID (ARRAY buffer of struct { K k; T v; }).
   K_LT may run user code that allocates or throws: data is written only once the order is known.
   When K is a scalar (bool, i8..u64, f32, f64) and K_LT(a, b) is written as (a < b) or ((a) < (b)), large inputs are radix
   sorted. NaNs end up at unspecified positions; -0.0 equals 0.0. Any other K_LT is called: an enum may bring its own order.

   The sort itself is a second template in this file, also used by list.h. It is selected by defining SX (prefix),
   SX_E (element type), SX_KEY(p) (pointer to the key of element *p), SX_LT(a, b) (compares two elements) and SX_PLAIN (the
   key is a scalar compared with `<`). With neither S nor SX, the file only defines shared macros. */
#ifndef CY_CAT
#define CY_CAT_(a, b) a##b
#define CY_CAT(a, b) CY_CAT_(a, b)
#endif
/* GCC merges functions with equal code (-fipa-icf) but may then specialise the survivor for the arguments of only some of the
   callers: 16.2 at -O2 and -O3 made [1] * 1000 write as many elements as [0.5] * 100000 elsewhere in the program. */
#ifndef CY_FN
#if defined(__has_attribute)
#if __has_attribute(no_icf)
#define CY_FN __attribute__((unused, no_icf))
#endif
#endif
#ifndef CY_FN
#define CY_FN CY_UNUSED
#endif
#endif

#ifndef CY_SORT_COMMON_
#define CY_SORT_COMMON_
#define CY_SORT_MIN_RUN 16
#define CY_SORT_LOCAL_BYTES 2048 /* sorts that fit use the C stack, which the GC scans, instead of a buffer */
#define CY_SORT_LOCAL_N(E) (sizeof(E) * 4 <= CY_SORT_LOCAL_BYTES ? (i64)(CY_SORT_LOCAL_BYTES / sizeof(E)) : 1)

/* Hides where a comparison result comes from: GCC would turn the selection below back into an unpredictable branch. */
static inline CY_FN i64 cy_opaque(bool b) { i64 v = b; __asm__("" : "+r"(v)); return v; }
#define CY_PICK(cond, a, b) ((__typeof__(b))((const char*)(b) + (((const char*)(a) - (const char*)(b)) & -(cond))))

/* Radix keys: maps from a scalar to a u64 that sorts the same way. */
#define CY_RADIX_INT_(T, bias) \
  static inline CY_FN u64 cy_radix_##T(const void* p) { T v; memcpy(&v, p, sizeof v); return (u64)v + (bias); }
CY_RADIX_INT_(bool, 0) CY_RADIX_INT_(u8, 0) CY_RADIX_INT_(u16, 0) CY_RADIX_INT_(u32, 0) CY_RADIX_INT_(u64, 0)
CY_RADIX_INT_(i8, 1ull << 7) CY_RADIX_INT_(i16, 1ull << 15) CY_RADIX_INT_(i32, 1ull << 31) CY_RADIX_INT_(i64, 1ull << 63)
#undef CY_RADIX_INT_
/* Floats are sign and magnitude: negate the magnitude of negative ones. Both zeros give the same key. */
static inline CY_FN u64 cy_radix_f64(const void* p) {
  u64 b, sign;
  memcpy(&b, p, sizeof b);
  sign = 0 - (b >> 63);
  return (((b & ~(1ull << 63)) ^ sign) - sign) + (1ull << 63);
}
static inline CY_FN u64 cy_radix_f32(const void* p) {
  u32 b, sign;
  memcpy(&b, p, sizeof b);
  sign = 0 - (b >> 31);
  return (((b & ~(1u << 31)) ^ sign) - sign) + (1u << 31);
}
static inline CY_FN u64 cy_radix_none(const void* p) { return 0; }
#define CY_RADIX_KEY(p) _Generic(*(p), bool: cy_radix_bool, i8: cy_radix_i8, i16: cy_radix_i16, i32: cy_radix_i32, \
  i64: cy_radix_i64, u8: cy_radix_u8, u16: cy_radix_u16, u32: cy_radix_u32, u64: cy_radix_u64, f32: cy_radix_f32, \
  f64: cy_radix_f64, default: cy_radix_none)(p)
#define CY_IS_SCALAR(T) _Generic(*(T*)0, bool: 1, i8: 1, i16: 1, i32: 1, i64: 1, u8: 1, u16: 1, u32: 1, u64: 1, \
  f32: 1, f64: 1, default: 0)
#define CY_IS_FLOAT(T) _Generic(*(T*)0, f32: 1, f64: 1, default: 0)
/* Whether the text of a comparison of x and y is just that */
#define CY_PLAIN_(op, ...) (__builtin_strcmp(#__VA_ARGS__, "(x " op " y)") == 0 || __builtin_strcmp(#__VA_ARGS__, "((x) " op " (y))") == 0)
#define CY_PLAIN_LT(...) CY_PLAIN_("<", __VA_ARGS__)
#define CY_PLAIN_EQ(...) CY_PLAIN_("==", __VA_ARGS__)
#endif

#ifdef SX /* ================================================================ the sort template */

#define SX_(name) CY_CAT(SX, _##name)
#define SX_POINTER (__builtin_classify_type(*SX_KEY((SX_E*)0)) == 5)

/* Comparing objects misses the cache. Fetching keys that are due soon lets the misses overlap. */
static inline CY_FN void SX_(prefetch_)(const SX_E* p) {
  const char* o = NULL;
  memcpy(&o, SX_KEY(p), sizeof *SX_KEY(p) < sizeof o ? sizeof *SX_KEY(p) : sizeof o);
  __builtin_prefetch(o);
  __builtin_prefetch(o + 40); /* the text of a short string */
}

static CY_FN void SX_(flip_)(SX_E* a, i64 n) {
  for (i64 i = 0, j = n - 1; i < j; i++, j--) { SX_E t = a[i]; a[i] = a[j]; a[j] = t; }
}

/* Length of the run at the start of a, which is ascending on return. In a descending run each group of equal elements is
   flipped before the whole run is, so their order survives. */
static CY_FN i64 SX_(natural_)(SX_E* a, i64 n) {
  i64 i = 1, equal = 0; /* start of the current group */
  for (; i < n; i++) {
    if (SX_LT(a[i], a[i - 1])) { SX_(flip_)(a + equal, i - equal); equal = i; }
    else if (SX_LT(a[i - 1], a[i])) break;
  }
  if (equal > 0) {
    SX_(flip_)(a + equal, i - equal);
    SX_(flip_)(a, i);
  } else {
    for (i += i < n; i < n && !SX_LT(a[i], a[i - 1]);) i++; /* a[i] > a[i - 1] is known if the loop broke off */
  }
  return i;
}

/* Sorts a short prefix of a, at least a natural run, and returns its length. */
static CY_FN i64 SX_(run_)(SX_E* a, i64 n) {
  i64 i = SX_(natural_)(a, n), end = n < CY_SORT_MIN_RUN ? n : CY_SORT_MIN_RUN;
  if (SX_POINTER) for (i64 k = i + 1; k < end; k++) SX_(prefetch_)(a + k);
  for (; i < end; i++) {
    SX_E v = a[i];
    i64 j = i;
    for (; j > 0 && SX_LT(v, a[j - 1]); j--) a[j] = a[j - 1];
    a[j] = v;
  }
  return i;
}

/* Merges the sorted runs [0, m) and [m, n) from both ends at once: two independent chains of comparisons without
   unpredictable branches. tmp has room for n elements and keeps all of them visible to the GC. */
static CY_FN void SX_(merge_)(SX_E* a, i64 m, i64 n, SX_E* tmp) {
  if (!SX_LT(a[m], a[m - 1])) return;
  memcpy(tmp, a, (size_t)n * sizeof(SX_E));
  const SX_E *l = tmp, *lend = tmp + m, *r = lend, *rend = tmp + n, *s;
  SX_E *lo = a, *hi = a + n;
  while (l < lend && r < rend) {
    i64 k = lend - l < rend - r ? lend - l : rend - r; /* no run can end within k steps */
    for (; k > 0; k--) {
      if (SX_POINTER && k > 8) { SX_(prefetch_)(l + 8); SX_(prefetch_)(r + 8); SX_(prefetch_)(lend - 9); SX_(prefetch_)(rend - 9); }
      i64 right = cy_opaque(SX_LT(*r, *l));
      s = CY_PICK(right, r, l);
      *lo++ = *s; r += right; l += !right;
      i64 left = cy_opaque(SX_LT(rend[-1], lend[-1]));
      s = CY_PICK(left, lend, rend);
      *--hi = s[-1]; lend -= left; rend -= !left;
    }
  }
  if (l > lend || r > rend) memcpy(a, tmp, (size_t)n * sizeof(SX_E)); /* SX_LT contradicts itself: lose nothing */
  else if (l < lend) memcpy(lo, l, (size_t)(lend - l) * sizeof(SX_E));
  else if (r < rend) memcpy(lo, r, (size_t)(rend - r) * sizeof(SX_E));
}

/* Natural merge sort with the powersort merge policy: near-optimal merge order for the runs found in the input. */
static CY_FN void SX_(msort_)(SX_E* a, i64 n, SX_E* tmp) {
  i64 start[66]; int depth[66], top = 0; /* depth[i]: merge-tree level of the boundary after run i, increasing */
  u64 scale = ((1ull << 62) + (u64)n - 1) / (u64)n;
  i64 lo = 0, end = SX_(run_)(a, n);
  for (;;) {
    i64 next = end < n ? end + SX_(run_)(a + end, n - end) : n;
    int d = end < n ? __builtin_clzll((u64)(lo + end) * scale ^ (u64)(end + next) * scale) : 0;
    while (top > 0 && depth[top - 1] >= d) {
      i64 s = start[--top];
      SX_(merge_)(a + s, lo - s, end - s, tmp);
      lo = s;
    }
    if (end == n) return;
    start[top] = lo; depth[top++] = d;
    lo = end; end = next;
  }
}

/* LSD radix sort on the bytes of the key that differ. When there are many, the upper ones settle nearly everything and the
   few elements that agree in them are sorted by comparison. n < 2^32, tmp holds n elements. */
static CY_FN void SX_(radix_)(SX_E* a, i64 n, SX_E* tmp) {
  u32 hist[8][256];
  int shift[8], digits = 0;
  const int enough = (64 - __builtin_clzll((u64)n) + 16 + 7) / 8; /* bytes */
  u64 first = CY_RADIX_KEY(SX_KEY(a)), diff = 0;
  for (i64 i = 1; i < n; i++) diff |= CY_RADIX_KEY(SX_KEY(a + i)) ^ first;
  for (int s = 56; s >= 0 && digits < enough; s -= 8) if (diff >> s & 255) shift[digits++] = s;
  memset(hist, 0, (size_t)digits * sizeof hist[0]);
  for (i64 lo = 0; lo < n; lo += 512) { /* in blocks that stay in the L1 cache */
    i64 hi = n - lo < 512 ? n : lo + 512;
    for (int d = 0; d < digits; d++)
      for (i64 i = lo; i < hi; i++) hist[d][CY_RADIX_KEY(SX_KEY(a + i)) >> shift[d] & 255]++;
  }
  SX_E *src = a, *dst = tmp;
  for (int d = digits - 1; d >= 0; d--) {
    u32* pos = hist[d], sum = 0;
    for (int b = 0; b < 256; b++) { u32 c = pos[b]; pos[b] = sum; sum += c; }
    for (i64 i = 0; i < n; i++) dst[pos[CY_RADIX_KEY(SX_KEY(src + i)) >> shift[d] & 255]++] = src[i];
    SX_E* t = src; src = dst; dst = t;
  }
  if (src != a) memcpy(a, src, (size_t)n * sizeof(SX_E));
  const int low = shift[digits - 1];
  if ((diff & ((1ull << low) - 1)) == 0) return;
  for (i64 i = 0, j; i < n; i = j) {
    u64 top = CY_RADIX_KEY(SX_KEY(a + i)) >> low;
    for (j = i + 1; j < n && CY_RADIX_KEY(SX_KEY(a + j)) >> low == top;) j++;
    if (j - i > 1) SX_(msort_)(a + i, j - i, tmp);
  }
}

/* Sorts a[0..n) with plain keys, whose first `run` elements are in order already. tmp has room for n elements. */
static CY_FN void SX_(plain_)(SX_E* a, i64 run, i64 n, SX_E* tmp) {
  if (run == n) return;
  if (n >= 80 && n < (1ll << 32)) {
    if (run >= n / 2) { /* elements appended to a sorted list */
      SX_(plain_)(a + run, SX_(natural_)(a + run, n - run), n - run, tmp);
      SX_(merge_)(a, run, n, tmp);
      return;
    }
    int descents = 0;
    for (i64 i = run; i < n && descents <= 12; i++) descents += SX_LT(a[i], a[i - 1]);
    if (descents > 12) { SX_(radix_)(a, n, tmp); return; }
  }
  SX_(msort_)(a, n, tmp);
}

/* Sorts a[0..n). tmp has room for n elements; with SX_PLAIN pass NULL: no user code runs, so memory that nobody looks into is used.
   Returns false when that fails. */
static CY_FN bool SX_(order_)(SX_E* a, i64 n, SX_E* tmp) {
  if (n <= CY_SORT_MIN_RUN) { /* one run, nothing to merge */
    if (n > 1) SX_(run_)(a, n);
    return true;
  }
  if (!SX_PLAIN) { SX_(msort_)(a, n, tmp); return true; }
  i64 run = SX_(natural_)(a, n);
  if (run == n) return true;
  SX_E local[CY_SORT_LOCAL_N(SX_E)];
  if (n > CY_SORT_LOCAL_N(SX_E) && !(tmp = cy_scratch((size_t)n * sizeof(SX_E)))) return false;
  SX_(plain_)(a, run, n, tmp ? tmp : local);
  if (tmp) cy_scratch_end(tmp, (size_t)n * sizeof(SX_E));
  return true;
}

#undef SX_
#undef SX_POINTER
#undef SX_PLAIN
#undef SX
#undef SX_E
#undef SX_KEY
#undef SX_LT

#elif defined(S) /* ============================================================= sorting by key */

#define S_(name) CY_CAT(S, _##name)
typedef struct { K k; T v; } S_(pair_);
#define SX S
#define SX_E CY_CAT(S, _pair_)
#define SX_KEY(p) (&(p)->k)
#define SX_LT(a, b) K_LT((a).k, (b).k)
#define SX_PLAIN (CY_IS_SCALAR(K) && CY_PLAIN_LT(K_LT(x, y)))
#include "sortkey.h"
#ifdef K_WORDS
#include "sortcode.h"
#define SK_CODES 1
#endif

/* Never part of its caller, see list.h. */
__attribute__((noinline)) static CY_FN void S_(sort)(T* data, K const* keys, i64 n, bool reverse) {
  if (n < 2) return;
#ifdef SK_CODES
  if (n >= 64 && S_(codes)(data, keys, n, reverse)) return;
#endif
  const bool plain = CY_IS_SCALAR(K) && CY_PLAIN_LT(K_LT(x, y));
  S_(pair_) local[CY_SORT_LOCAL_N(S_(pair_))], *a = local;
  i64 total = plain || n <= CY_SORT_MIN_RUN ? n : 2 * n;
  size_t bytes = (size_t)total * sizeof *a;
  if (total > CY_SORT_LOCAL_N(S_(pair_))) a = plain ? cy_scratch(bytes) : (void*)((char*)cy_alloc(8 + bytes, SK_TID) + 8);
  bool ok = a != NULL;
  if (ok) {
    /* Sorting the reversed input and reversing the result gives a stable descending order. */
    for (i64 i = 0; i < n; i++) { i64 j = reverse ? n - 1 - i : i; a[i].k = keys[j]; a[i].v = data[j]; }
    ok = S_(order_)(a, n, plain ? NULL : a + n);
    if (ok) for (i64 i = 0; i < n; i++) data[reverse ? n - 1 - i : i] = a[i].v;
  }
  if (a != local && plain) { if (a) cy_scratch_end(a, bytes); }
  else if (a != local && !SK_HASPTR) cy_give_back((char*)a - 8);
  if (!ok) cy_raise(CY_E_MEMORY, NULL, "out of memory while sorting");
}

#undef S_
#undef S
#undef SK_CODES
#undef T
#undef K
#undef K_LT
#undef SK_HASPTR
#undef SK_TID
#endif
