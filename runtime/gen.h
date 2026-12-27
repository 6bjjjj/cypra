/* Small inline helpers used only by generated code. */
#ifndef CYPRA_GEN_H
#define CYPRA_GEN_H

/* Makes a local observable by callees, so its value survives a longjmp into this frame. */
#define CY_ESC(v) __asm__ volatile("" : : "r"(&(v)) : "memory")
/* The header of a constant text, which begins like an object of the heap: CY_T_BYTES and no hash yet */
#define BG_TEXT_HEAD "\2\0\0\0" "\0\0\0\0"
_Static_assert(CY_T_BYTES == 2, "BG_TEXT_HEAD");
/* For functions with a CY_TRY: gcc 13 puts two words of a variable that lives across a setjmp into one vector BEFORE they get their new values
   (seen with `for e in texts: try: ... e ...`, where the round then worked with the text of the round before). And its pass that moves statements to
   the place of their use moves them across the setjmp, too, and then gcc gives up ("SSA corruption", tests/regress/pieces_01.cyp). */
#if defined(__GNUC__) && !defined(__clang__)
#define BG_TRIES __attribute__((optimize("no-tree-slp-vectorize", "no-tree-sink")))
#else
#define BG_TRIES
#endif
#define CY_RANGE_MAX ((i64)1 << 61)
#ifndef BG_BARE
#define BG_BARE 0 /* how many types without object headers the program has (cy_alloc_bare) */
#endif

/* v is a list that only this function knows, see cgen/own.rs. Its header is a C variable, which gcc keeps in registers where it can, and its first
   n elements need no memory of the heap. `keep` keeps the memory of the heap visible to the collector. BG_OWN0: n = 0. */
#define BG_OWN(L, T, keep, v, tid, btid, n) \
  struct { CyObj h; T e[n]; } first_##v; first_##v.h = (CyObj){ btid, CY_FIRST }; \
  L own_##v __attribute__((cleanup(keep))) = { { tid, 0 }, first_##v.e, (void*)0, (void*)(intptr_t)(n) }; L* const v = &own_##v
#define BG_OWN0(L, keep, v, tid) L own_##v __attribute__((cleanup(keep))) = { { tid, 0 }, 0, 0, 0 }; L* const v = &own_##v
#define BG_ROOM_MOST 1024
/* The same for a list that other functions fill (cgen/makers.rs): `room` knows how long the last ones became, and there is that much memory for it on
   the stack, up to 4 KB, unless the stack is deep already: functions that call themselves must not need much more of it than before. */
CY_INLINE i64 bg_own_room(const u32* room, size_t size) {
  const i64 n = __atomic_load_n(room, __ATOMIC_RELAXED), most = (i64)(4096 / size);
  if (CY_UNLIKELY((char*)cy_th.stack_base - (char*)__builtin_frame_address(0) > 2 << 20)) return 0;
  return n < most ? n : most;
}
/* On the stack more room than needed costs nothing: it is a power of two and never becomes less. */
CY_INLINE void bg_learn_most(u32* room, i64 n) {
  const u32 r = __atomic_load_n(room, __ATOMIC_RELAXED);
  if (CY_UNLIKELY(n > r) && r < BG_ROOM_MOST) __atomic_store_n(room, n >= BG_ROOM_MOST ? BG_ROOM_MOST : n <= 16 ? 16 : 2u << (31 - __builtin_clz((u32)n - 1)), __ATOMIC_RELAXED);
}
#define BG_OWN_ROOM(L, T, keep, v, tid, btid, room) \
  const i64 n_##v = bg_own_room(&room, sizeof(T)); \
  CyObj* const first_##v = __builtin_alloca(sizeof(CyObj) + (size_t)n_##v * sizeof(T)); *first_##v = (CyObj){ btid, CY_FIRST }; \
  L own_##v __attribute__((cleanup(keep))) = { { tid, 0 }, (void*)(first_##v + 1), (void*)0, (void*)(intptr_t)n_##v }; L* const v = &own_##v
/* Appends a short text to a list of bytes with room for 16 more: both words of it are stored, only its length counts. False: not done.
   The words are stored one after the other for the reason given at cy_sb_str. */
#define BG_ADD_SHORT(l, s) ({ CyListU8* const l_ = (CyListU8*)(l); CyS s_ = (s); const i64 n_ = CY_LEN(l_), m_ = (i64)(s_.b >> 56 & 15); const bool ok_ = (i64)s_.b < 0 && CY_CAP(l_) - n_ >= 16; \
  if (CY_LIKELY(ok_)) { __asm__("" : "+r"(s_.a), "+r"(s_.b)); u8* const d_ = l_->data + n_; memcpy(d_, &s_.a, 8); memcpy(d_ + 8, &s_.b, 8); CY_SET_LEN(l_, n_ + m_); } ok_; })
/* Header of a list of n elements somewhere in memory, for code that only looks at it */
#define BG_VIEW(d, n) { { 0, 0 }, (void*)(d), (void*)(intptr_t)(n), (void*)(intptr_t)(n) }
/* A list without elements, for loops that read the header of a list before they know that there is one */
static const CY_UNUSED struct { CyObj h; void *data, *len, *cap; } bg_no_list;
/* An object must stay alive until here, though only addresses inside of it are used. */
#define BG_HOLD(p) __asm__ volatile("" : : "g"(p))

/* Looking for the first of many bytes, see cgen/search.rs. The generated code says how many it takes at a time with the word BG_SCAN_BYTES, so that
   versions of a function for other processors can have another number there; it has to be the first argument of all these macros. */
#ifndef BG_SCAN_BYTES
#define BG_SCAN_BYTES 16
#endif
typedef u8 bg_vec16 __attribute__((vector_size(16)));
typedef u8 bg_raw16 __attribute__((vector_size(16), aligned(1), may_alias));
#define BG_JOIN_(a, b) a##b
#define BG_JOIN(a, b) BG_JOIN_(a, b)
#define BG_VEC(w) BG_JOIN(bg_vec, w)
#define BG_VLOAD(w, p) ((BG_VEC(w))*(const BG_JOIN(bg_raw, w)*)(const void*)(p))
/* 255 in every lane where the comparison with the byte y is true, else 0 */
#define BG_VIS(w, x, op, y) ((BG_VEC(w))(((BG_VEC(w))(x)) op (u8)(y)))
#define BG_VALL(w, c) ((BG_VEC(w)){0} - (u8)((c) != 0))
/* Is there a lane that is not 0, and which is the first one? */
#define BG_VANY(w, m) BG_JOIN(bg_vany, w)(m)
#define BG_VFIRST(w, m) BG_JOIN(bg_vfirst, w)(m)
#if defined(__SSE2__)
CY_INLINE unsigned bg_vany16(bg_vec16 m) { return (unsigned)__builtin_ia32_pmovmskb128((char __attribute__((vector_size(16))))m); }
CY_INLINE int bg_vfirst16(bg_vec16 m) { return __builtin_ctz(bg_vany16(m)); }
#else
typedef u64 bg_two __attribute__((vector_size(16)));
CY_INLINE bool bg_vany16(bg_vec16 m) { return (((bg_two)m)[0] | ((bg_two)m)[1]) != 0; }
CY_INLINE int bg_vfirst16(bg_vec16 m) {
  const u64 x = ((bg_two)m)[0], y = ((bg_two)m)[1];
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  return x ? __builtin_ctzll(x) >> 3 : 8 + (__builtin_ctzll(y) >> 3);
#else
  return x ? __builtin_clzll(x) >> 3 : 8 + (__builtin_clzll(y) >> 3);
#endif
}
#endif

/* Do two ranges of memory, given by their first and last element, have nothing in common? */
/* p[k * 32 + i] = y[i][from + k] for i < w, k < n: the numbers of up to 32 lists side by side (tables.rs) */
typedef struct __attribute__((may_alias)) BgAnyList { CY_LIST_FIELDS(void) } BgAnyList;
#ifdef __clang__
#define BG_MIX(M, a, b, ...) __builtin_shufflevector(a, b, __VA_ARGS__)
#else
#define BG_MIX(M, a, b, ...) __builtin_shuffle(a, b, (M){ __VA_ARGS__ })
#endif
#define BG_SIDE(E, V, M) \
CY_INLINE void bg_side_##E(E* p, const void* y, int w, i64 from, i64 n) { \
  const BgAnyList* const* const ys = y; \
  int i = 0; \
  for (; i + 4 <= w; i += 4) { \
    const E *const a = (const E*)ys[i]->data + from, *const b = (const E*)ys[i + 1]->data + from, *const c = (const E*)ys[i + 2]->data + from, *const d = (const E*)ys[i + 3]->data + from; \
    i64 k = 0; \
    for (; k + 4 <= n; k += 4) { \
      const V a4 = *(const V*)(a + k), b4 = *(const V*)(b + k), c4 = *(const V*)(c + k), d4 = *(const V*)(d + k); \
      const V ab = BG_MIX(M, a4, b4, 0, 4, 2, 6), AB = BG_MIX(M, a4, b4, 1, 5, 3, 7), cd = BG_MIX(M, c4, d4, 0, 4, 2, 6), CD = BG_MIX(M, c4, d4, 1, 5, 3, 7); \
      E* const q = p + k * 32 + i; \
      *(V*)q = BG_MIX(M, ab, cd, 0, 1, 4, 5); *(V*)(q + 32) = BG_MIX(M, AB, CD, 0, 1, 4, 5); *(V*)(q + 64) = BG_MIX(M, ab, cd, 2, 3, 6, 7); *(V*)(q + 96) = BG_MIX(M, AB, CD, 2, 3, 6, 7); \
    } \
    for (; k < n; k++) { E* const q = p + k * 32 + i; q[0] = a[k]; q[1] = b[k]; q[2] = c[k]; q[3] = d[k]; } \
  } \
  for (; i < w; i++) { const E* const a = (const E*)ys[i]->data + from; for (i64 k = 0; k < n; k++) p[k * 32 + i] = a[k]; } \
}
typedef f64 BgD4 __attribute__((vector_size(32), aligned(8), may_alias));
typedef i64 BgL4 __attribute__((vector_size(32)));
typedef f32 BgF4 __attribute__((vector_size(16), aligned(4), may_alias));
typedef int BgJ4 __attribute__((vector_size(16)));
BG_SIDE(f64, BgD4, BgL4)
BG_SIDE(f32, BgF4, BgJ4)
/* Is none of the n rows this list? For a loop with a rounds of b rounds (apart.rs); false, too, when looking takes long beside them. */
static inline CY_UNUSED bool bg_no_row(void* const* rows, i64 n, const void* list, i64 a, i64 b) {
  if (n > 256 && (f64)n > 256 + (f64)a * (f64)b / 8) return false;
  u64 same = 0;
  for (i64 i = 0; i < n; i++) same |= rows[i] == list;
  return !same;
}
/* Are the rows from first to last, in either direction, all different lists, and none of them one of the many[i] lists in others[i]? */
static CY_UNUSED __attribute__((noinline)) bool bg_rows_apart(void* const* rows, i64 n, i64 first, i64 last, int k, void* const* const* others, const i64* many) {
  if (first > last) { const i64 x = first; first = last; last = x; }
  if (first < 0 || last >= n) return false;
  const i64 count = last - first + 1;
  i64 all = 0;
  for (int i = 0; i < k; i++) all += many[i];
  if (count > 1 << 20 || all > 16 * count + 1024) return false;
  u64 mask = 31;
  while (mask < 2 * (u64)count) mask = 2 * mask + 1;
  void** const set = __builtin_calloc(mask + 1, sizeof *set);
  bool ok = set != NULL;
#define BG_SLOT(p) u64 h = (u64)(uintptr_t)(p) * 0x9E3779B97F4A7C15ull >> 32 & mask; while (set[h] && set[h] != (p)) h = (h + 1) & mask
  for (i64 i = first; ok && i <= last; i++) { BG_SLOT(rows[i]); ok = !set[h]; set[h] = rows[i]; }
  for (int j = 0; ok && j < k; j++) for (i64 i = 0; ok && i < many[j]; i++) { BG_SLOT(others[j][i]); ok = !set[h]; }
#undef BG_SLOT
  __builtin_free(set);
  return ok;
}
/* Places of one list that rounds of a loop store to and use, see `far` in cgen/depend.rs: s0 and s1 are the place that is stored to in the round with the least and the largest counter,
   r0 and r1 the other place there, or r all that it can be. A place below 0 counts from the end of the list: then nothing is known. */
typedef struct { i64 lo, hi; } BgSpan;
static inline CY_UNUSED bool bg_low(i64 s0, i64 s1, i64 r0, i64 r1) { return (s0 | s1 | r0 | r1) >= 0; }
/* Both move by k in each round: the round that stores to the place of this one is d / k rounds later. `way`: -1 when the loop goes down; `side` rounds are done together; `before`: they read
   before they store; `own`: a round may meet itself. */
static inline CY_UNUSED bool bg_far(i64 s0, i64 s1, i64 r0, i64 r1, i64 k, i64 way, i64 side, bool before, bool own) {
  if ((s0 | s1 | r0 | r1) < 0) return false;
  const i64 d = r0 - s0;
  if (d == 0) return own;
  if (d % k != 0) return true;
  const i64 t = d / k * way;
  return t >= side || t <= -side || (before && t > 0);
}
static inline CY_UNUSED bool bg_beside(i64 s0, i64 s1, BgSpan r) { return (s0 | s1 | r.lo) >= 0 && ((s0 < r.lo && s1 < r.lo) || (s0 > r.hi && s1 > r.hi)); }
/* All distances are multiples of n, and the rounds that are done together do not come that far. */
static inline CY_UNUSED bool bg_turns(i64 s0, i64 s1, BgSpan r, i64 far, i64 n) { return (s0 | s1 | r.lo) >= 0 && far < (n < 0 ? -n : n); }
static inline CY_UNUSED bool bg_apart(const char* a, const char* b, const char* c, const char* d) { return b < c || d < a; }
/* Smallest and largest product of two ranges; false on overflow */
static inline CY_UNUSED bool bg_span_mul(i64 a, i64 b, i64 c, i64 d, i64* lo, i64* hi) {
  i64 p, q, r, s;
  if (__builtin_mul_overflow(a, c, &p) || __builtin_mul_overflow(a, d, &q) || __builtin_mul_overflow(b, c, &r) || __builtin_mul_overflow(b, d, &s)) return false;
  i64 x = p < q ? p : q, y = r < s ? r : s, u = p > q ? p : q, v = r > s ? r : s;
  *lo = x < y ? x : y;
  *hi = u > v ? u : v;
  return true;
}
static CyObj cy_unit_obj CY_UNUSED = { CY_T_BYTES, 0 };

/* An enum that is a reference to its payload: the low four bits are the number of the variant (compiler: cgen/enums.rs). In enums with
   more than 16 of them, 15 means that the object has a type id, which is never below 16. */
typedef struct CyEnum CyEnum;
CY_INLINE u32 bg_enum_tag(const CyEnum* v) {
  const u32 k = (u32)(uintptr_t)v & 15;
  return k < 15 ? k : ((const CyObj*)(const void*)((const char*)v - 15))->tid;
}
/* Floats in the words of an enum that is a value */
CY_INLINE u64 bg_bits64(f64 v) { u64 b; memcpy(&b, &v, sizeof b); return b; }
CY_INLINE u32 bg_bits32(f32 v) { u32 b; memcpy(&b, &v, sizeof b); return b; }
CY_INLINE f64 bg_float64(u64 b) { f64 v; memcpy(&v, &b, sizeof v); return v; }
CY_INLINE f32 bg_float32(u32 b) { f32 v; memcpy(&v, &b, sizeof v); return v; }

static CY_UNUSED void bg_leave(CyFrame* f) { cy_th.frames = f->prev; }
#define BG_FRAME(name_) CyFrame fr_ __attribute__((cleanup(bg_leave), unused)) = { cy_th.frames, name_, 0 }; cy_th.frames = &fr_

#ifdef CY_PYBRIDGE_H
/* The object of a box must stay alive until here. */
#define BG_KEEP(p) __asm__ volatile("" : : "r"(p))
/* New reference to the object of a box */
static CY_UNUSED void* bg_py_ref(CyPy* b) {
  CyPy* w = cy_py_wrap(b->o);
  void* o = w->o;
  w->o = NULL; /* like a dropped box */
  BG_KEEP(b);
  return o;
}
#endif

/* math functions that raise like Python's instead of returning nan or inf */
CY_COLD static CY_UNUSED CY_NORET void bg_domain(const char* f, const CyLoc* loc) { cy_raise_more(CY_E_VALUE, loc, "math domain error", "in %s()", f); }
CY_COLD static CY_UNUSED CY_NORET void bg_range(const char* f, const CyLoc* loc) { cy_raise_more(CY_E_OVERFLOW, loc, "math range error", "in %s()", f); }
#define BG_M1(f, bad) CY_INLINE f64 bg_m_##f(f64 x, const CyLoc* loc) { if (CY_UNLIKELY(bad)) bg_domain(#f, loc); return __builtin_##f(x); }
BG_M1(sqrt, x < 0.0)
BG_M1(sin, __builtin_isinf(x))
BG_M1(cos, __builtin_isinf(x))
BG_M1(tan, __builtin_isinf(x))
BG_M1(asin, x < -1.0 || x > 1.0)
BG_M1(acos, x < -1.0 || x > 1.0)
BG_M1(acosh, x < 1.0)
BG_M1(atanh, x <= -1.0 || x >= 1.0)
BG_M1(log2, x <= 0.0)
BG_M1(log10, x <= 0.0)
BG_M1(log1p, x <= -1.0)
#define BG_M2(f) CY_INLINE f64 bg_m_##f(f64 x, const CyLoc* loc) { f64 r = __builtin_##f(x); if (CY_UNLIKELY(__builtin_isinf(r)) && !__builtin_isinf(x)) bg_range(#f, loc); return r; }
BG_M2(exp)
BG_M2(exp2)
BG_M2(expm1)
BG_M2(sinh)
BG_M2(cosh)
CY_INLINE f64 bg_m_fmod(f64 x, f64 y, const CyLoc* loc) {
  if (CY_UNLIKELY(y == 0.0 || __builtin_isinf(x)) && x == x && y == y) bg_domain("fmod", loc);
  return __builtin_fmod(x, y);
}

/* Marks obj as being shown; false when it already is: a cycle. */
bool cy_show_deep(const void* obj);
static CY_UNUSED bool bg_show_enter(const void* obj) {
  const i32 n = cy_th.show_depth;
  if (CY_UNLIKELY(n >= CY_SHOWN)) return cy_show_deep(obj);
  for (i32 i = 0; i < n; i++) if (cy_th.showing[i] == obj) return false;
  cy_th.showing[n] = obj;
  cy_th.show_depth = n + 1;
  return true;
}

CY_INLINE i64 bg_shl(i64 a, i64 n, const CyLoc* loc) {
  if (__builtin_constant_p(a) && a > 0) { /* 1 << n: how far a can go is known. Everything else is an error. */
    if (CY_UNLIKELY((u64)n >= (u64)__builtin_clzll((u64)a))) { cy_shl(a, n, loc); __builtin_unreachable(); }
    return (i64)((u64)a << n);
  }
  if (CY_LIKELY((u64)n < 63)) { i64 r = (i64)((u64)a << n); if (CY_LIKELY((r >> n) == a)) return r; }
  return cy_shl(a, n, loc);
}
/* The same for a constant n below 63. The only call on the rare path does not return, which leaves the C compiler all registers. */
/* As a question about the range of a, which the C compiler can answer itself when it knows something about a (an index that was checked) */
#define BG_SHLK(a, n, loc) ({ i64 a_ = (a); if (CY_UNLIKELY(a_ < -((i64)1 << (63 - (n))) || a_ > ((i64)1 << (63 - (n))) - 1)) cy_fail_overflow(loc); (i64)((u64)a_ << (n)); })
/* In front of a loop that only runs when a test has failed that nearly never does (cgen/few.rs): the C compiler puts it away from the other code
   and makes it small. */
CY_COLD static CY_UNUSED __attribute__((noinline)) void bg_slow_way(void) { __asm__ volatile(""); }
/* A function that returns the list which it has filled: how long the last ones became, so that the next one gets its room at once instead of
   growing step by step. It follows longer lists immediately and shorter ones slowly. */
CY_INLINE void bg_learn(u32* room, i64 n) {
  const u32 r = __atomic_load_n(room, __ATOMIC_RELAXED), k = n < BG_ROOM_MOST ? (u32)n : BG_ROOM_MOST;
  if (k != r) __atomic_store_n(room, k > r ? k : r - ((r - k + 7) >> 3), __ATOMIC_RELAXED);
}
/* int(v): the usual case without a call */
/* The processor gives -2**63 for a float that no i64 holds: the only result that needs a second look. bg_f2i_: from an f32 without a detour */
#if defined(__SSE2__) && defined(__x86_64__)
/* Not the intrinsics: gcc 13 calculates them itself for a number that it knows, but as 2**63 - 1 for one that is too large and as 0 for nan */
#ifdef __clang__ /* knows no %v; what it calculates itself is what the processor gives */
#define BG_CVT_cvttsd2si(v) (i64)__builtin_ia32_cvttsd2si64((double __attribute__((vector_size(16)))){ v })
#define BG_CVT_cvttss2si(v) (i64)__builtin_ia32_cvttss2si64((float __attribute__((vector_size(16)))){ v })
#else
#define BG_CVT_cvttsd2si(v) ({ i64 c_; __asm__("%vcvttsd2si %1, %0" : "=r"(c_) : "xm"(v)); c_; })
#define BG_CVT_cvttss2si(v) ({ i64 c_; __asm__("%vcvttss2si %1, %0" : "=r"(c_) : "xm"(v)); c_; })
#endif
#define BG_F2I(v, instruction) ({ \
  i64 r_; \
  if (__builtin_constant_p(v) && (v) >= -0x1p63 && (v) < 0x1p63) r_ = (i64)(v); \
  else { \
    r_ = BG_CVT_##instruction(v); \
    if (CY_UNLIKELY(r_ == INT64_MIN)) r_ = cy_f2i(v, loc); \
  } \
  r_; })
CY_INLINE i64 bg_f2i(f64 v, const CyLoc* loc) { return BG_F2I(v, cvttsd2si); }
CY_INLINE i64 bg_f2i_(f32 v, const CyLoc* loc) { return BG_F2I(v, cvttss2si); }
#else
CY_INLINE i64 bg_f2i(f64 v, const CyLoc* loc) { return CY_LIKELY(v >= -0x1p63 && v < 0x1p63) ? (i64)v : cy_f2i(v, loc); }
CY_INLINE i64 bg_f2i_(f32 v, const CyLoc* loc) { return bg_f2i(v, loc); }
#endif
/* a % b and a // b for b > 0; `once` needs 0 <= a < 2 * b, `near` -b <= a < 2 * b */
/* c ? a : b without a branch, for loops whose rounds run side by side: from `1 / (c ? 1 : x)` gcc makes a division in one of two branches, and then no vectors */
CY_INLINE f32 bg_pick32(bool c, f32 a, f32 b) { u32 m = -(u32)c, x, y; memcpy(&x, &a, 4); memcpy(&y, &b, 4); x = (x & m) | (y & ~m); memcpy(&a, &x, 4); return a; }
CY_INLINE f64 bg_pick64(bool c, f64 a, f64 b) { u64 m = -(u64)c, x, y; memcpy(&x, &a, 8); memcpy(&y, &b, 8); x = (x & m) | (y & ~m); memcpy(&a, &x, 8); return a; }
CY_INLINE i64 bg_mod_once(i64 a, i64 b) { return a >= b ? a - b : a; }
CY_INLINE i64 bg_mod_near(i64 a, i64 b) { return a < 0 ? a + b : a >= b ? a - b : a; }
CY_INLINE i64 bg_least(i64 a, i64 b) { return a < b ? a : b; }
CY_INLINE i64 bg_most(i64 a, i64 b) { return a > b ? a : b; }
/* (f64)x for |x| < 2**51, in a form that also works in vectors: without AVX-512 no processor converts several i64 at once. The bits of x become the
   lowest ones of 1.5 * 2**52, which is taken away again. */
CY_INLINE f64 bg_vf64(i64 x) { const u64 b = (u64)x + 0x4338000000000000ull; f64 d; memcpy(&d, &b, 8); return d - 6755399441055744.0; }
#define BG_KNOWN(n) (__builtin_constant_p(n) && (n) > 0) /* gcc does it better */
CY_INLINE i64 bg_mod_pos(i64 a, i64 b) { if (CY_SMALL2(a, b)) return (u32)a % (u32)b; i64 r = a % b; return r + (r >> 63 & b); }
CY_INLINE i64 bg_div_pos(i64 a, i64 b) { if (CY_SMALL2(a, b)) return (u32)a / (u32)b; i64 q = a / b; return q - (a % b < 0); }
/* The same for a that is not negative either */
CY_INLINE i64 bg_mod_any(i64 a, i64 b) { return !BG_KNOWN(b) && CY_SMALL2(a, b) ? (u32)a % (u32)b : a % b; }
CY_INLINE i64 bg_div_any(i64 a, i64 b) { return !BG_KNOWN(b) && CY_SMALL2(a, b) ? (u32)a / (u32)b : a / b; }
/* Does b divide a? For numbers other than 0 between -2**31 and 2**31, for all, and for a b that may be 0; see cgen/divides.rs */
#define BG_NEAR(x) ((u64)(x) + 0x7fffffffu <= 0xfffffffeu)
CY_INLINE bool bg_divides(i64 b, i64 a) { const f64 q = (f64)(i32)a / (f64)(i32)b; return q == (f64)(i32)q; }
CY_INLINE bool bg_divides_any(i64 b, i64 a) {
  if (CY_LIKELY(BG_NEAR(a) & BG_NEAR(b))) return bg_divides(b, a);
  return b == -1 || a % b == 0;
}
CY_INLINE bool bg_divides_or(i64 b, i64 a, const CyLoc* loc) { if (CY_UNLIKELY(b == 0)) cy_fail_zero_mod(loc); return bg_divides_any(b, a); }
/* a % b and a // b for a constant b > 0 in 32 bits, for blocks with narrow numbers (cgen/narrow.rs) */
CY_INLINE i32 bg_modn(i32 a, i32 b) { const i32 r = a % b; return r + (r >> 31 & b); }
CY_INLINE i32 bg_divn(i32 a, i32 b) { const i32 r = a % b; return a / b - (r < 0); }
/* a % c and a // c for a constant c and few bits, see small_divisor in cgen/masks.rs: a + add * c is in 0 ... 2**31 - 1 */
CY_INLINE i64 bg_div31(i64 a, u32 c, u32 add, u32 m, int s) { return (i64)((u64)(u32)(a + (i64)add * c) * m >> s) - (i64)add; }
CY_INLINE i64 bg_mod31(i64 a, u32 c, u32 add, u32 m, int s) { const u32 y = (u32)(a + (i64)add * c); return (i64)(u64)(y - (u32)((u64)y * m >> s) * c); }
/* The same outside of blocks (blocks.rs). The C compiler cannot see from the products how small the result is, and would keep checks behind it. In a
   block, where nothing is checked, being told keeps it from making vectors (gcc 13). */
CY_INLINE i64 bg_div31_(i64 a, u32 c, u32 add, u32 m, int s) { const i64 q = bg_div31(a, c, add, m, s); if ((u64)(q + add) > 0x7fffffffu / c) __builtin_unreachable(); return q; }
CY_INLINE i64 bg_mod31_(i64 a, u32 c, u32 add, u32 m, int s) { const i64 r = bg_mod31(a, c, add, m, s); if ((u64)r >= c) __builtin_unreachable(); return r; }
/* Without AVX2, products and comparisons of 64-bit integers in vectors are slower than one after the other */
#if defined(__AVX512VL__) && defined(__AVX512DQ__) && defined(__AVX512BW__)
#define BG_WIDE_VECTORS 2
#elif defined(__AVX2__)
#define BG_WIDE_VECTORS 1
#else
#define BG_WIDE_VECTORS 0
#endif
/* Rounds of a loop side by side in lanes, see cgen/masks.rs. w is 1 in functions for processors with AVX2: vectors of 32 bytes instead of 16;
   2 with AVX-512, which has twice as many registers for them and one instruction that picks by a mask. */
typedef f64 bg_mask_f0 __attribute__((vector_size(16))), bg_mask_f1 __attribute__((vector_size(32))), bg_mask_f2 __attribute__((vector_size(32)));
typedef i64 bg_mask_i0 __attribute__((vector_size(16))), bg_mask_i1 __attribute__((vector_size(32))), bg_mask_i2 __attribute__((vector_size(32)));
typedef u64 bg_mask_u0 __attribute__((vector_size(16))), bg_mask_u1 __attribute__((vector_size(32))), bg_mask_u2 __attribute__((vector_size(32)));
#define BG_MASK_F(w) BG_MASK_F_(w)
#define BG_MASK_F_(w) bg_mask_f##w
#define BG_MASK_I(w) BG_MASK_I_(w)
#define BG_MASK_I_(w) bg_mask_i##w
#define BG_MASK_U(w) BG_MASK_U_(w)
#define BG_MASK_U_(w) bg_mask_u##w
#define BG_MASK_N(w) ((w) ? 4 : 2) /* lanes of a vector */
#define BG_EACH(n) _Pragma("GCC unroll 8") for (int g_ = 0; g_ < (n); g_++)
#define BG_MASK_ALL_F(F, x) ((f64)(x) - (F){0}) /* x - 0.0 is x, also for -0.0 */
#define BG_MASK_ALL_I(I, x) ((i64)(x) + (I){0})
/* whole numbers below 2**51: they are the lowest bits of a float between 2**52 and 2**53 */
#define BG_MASK_I2F(F, x) ((F)((x) + 0x4338000000000000ll) - 6755399441055744.0)
/* x >> k with the sign: only newer processors have that for 64 bits */
#define BG_MASK_SAR(I, U, x, k) ((I)(((U)(x) + (1ull << 63)) >> (k)) - (i64)((1ull << 63) >> (k)))
/* one lane after the other: x and y are the numbers in it */
#define BG_MASK_1(V, a, e) ({ V r_; const __typeof__(a) a_ = (a); _Pragma("GCC unroll 8") for (int n_ = 0; n_ < (int)(sizeof(V) / 8); n_++) { const __typeof__(a_[0]) x = a_[n_]; r_[n_] = (e); } r_; })
#define BG_MASK_2(V, a, b, e) ({ V r_; const V a_ = (a), b_ = (b); _Pragma("GCC unroll 8") for (int n_ = 0; n_ < (int)(sizeof(V) / 8); n_++) { const __typeof__(a_[0]) x = a_[n_], y = b_[n_]; r_[n_] = (e); } r_; })
#define BG_MASK_PICK(w, m, a, b) BG_MASK_PICK_(w, m, a, b)
#define BG_MASK_PICK_(w, m, a, b) BG_MASK_PICK##w(m, a, b)
#define BG_MASK_PICK0(m, a, b) ({ const bg_mask_i0 m_ = (bg_mask_i0)(m); (__typeof__(a))(((bg_mask_i0)(a) & m_) | ((bg_mask_i0)(b) & ~m_)); })
#define BG_MASK_PICK2(m, a, b) ({ const bg_mask_i2 m_ = (bg_mask_i2)(m); (__typeof__(a))(((bg_mask_i2)(a) & m_) | ((bg_mask_i2)(b) & ~m_)); })
CY_INLINE void bg_extreme0(const bool least, const i64* d, i64 a, i64 b, i64* top, i64* at) { for (; a < b; a++) if (least ? d[a] < *top : d[a] > *top) { *top = d[a]; *at = a; } }
#define bg_extreme(w, least, d, a, b, top, at) bg_extreme_(w, least, d, a, b, top, at)
#define bg_extreme_(w, least, d, a, b, top, at) bg_extreme##w(least, d, a, b, top, at)
#define bg_extreme2(least, d, a, b, top, at) bg_extreme1(least, d, a, b, top, at)
/* How many rounds of a loop over the n elements p[0] ... do nothing, because none of these elements is OP x (< or >); at most n - 1, and fewer near the
   end of the list; see cgen/under.rs */
#define bg_under(w, T, p, n, x, OP) bg_under_(w, T, p, n, x, OP)
#define bg_under_(w, T, p, n, x, OP) bg_under##w(T, p, n, x, OP)
#define bg_under0(T, p, n, x, OP) 0LL
#define bg_under2(T, p, n, x, OP) bg_under1(T, p, n, x, OP)
#define bg_under1(T, p, n, x, OP) ({ typedef T V_ __attribute__((vector_size(32))); typedef char B_ __attribute__((vector_size(32))); const i64 n_ = (n), each_ = 32 / (i64)sizeof(T); i64 k_ = 0; \
  if (__builtin_types_compatible_p(__typeof__(*(p)), T)) { const V_ y_ = (T)(x) - (V_){0}; \
    while (k_ + each_ < n_) { V_ z_; memcpy(&z_, (p) + k_, 32); const u32 m_ = (u32)__builtin_ia32_pmovmskb256((B_)(z_ OP y_)); if (m_) { k_ += __builtin_ctz(m_) / (i64)sizeof(T); break; } k_ += each_; } } k_; })
#define BG_IN_RANGE(x) ((x) <= CY_RANGE_MAX && (x) >= -CY_RANGE_MAX)
/* the product of the lower halves */
#define BG_MASK_MULU(w, a, b) BG_MASK_MULU_(w, a, b)
#define BG_MASK_MULU_(w, a, b) BG_MASK_MULU##w(a, b)
#define BG_MASK_ANY(w, m) BG_MASK_ANY_(w, m)
#define BG_MASK_ANY_(w, m) BG_MASK_ANY##w(m)
#define BG_MASK_SQRT(w, x) BG_MASK_SQRT_(w, x)
#define BG_MASK_SQRT_(w, x) BG_MASK_SQRT##w(x)
#ifdef __x86_64__
#define BG_MASK_PICK1(m, a, b) ((__typeof__(a))__builtin_ia32_blendvpd256((bg_mask_f1)(b), (bg_mask_f1)(a), (bg_mask_f1)(m)))
/* The largest (or least) of d[a] ... d[b - 1] and the first place where it stands, when it is larger than *top; see cgen/largest.rs. A lane keeps the
   first place of its own largest element, so of equal ones the first of all is the one with the lowest place. */
#ifdef __AVX2__
#define BG_HERE_V3
#else
#define BG_HERE_V3 CY_V3
#endif
#define BG_BEYOND_(x, i, m, p) ({ const bg_mask_i1 x_ = (x), i_ = (i), h_ = (least ? x_ < m : x_ > m) | ((x_ == m) & (i_ < p) & (m != first)); p = BG_MASK_PICK1(h_, i_, p); m = BG_MASK_PICK1(h_, x_, m); })
#define BG_MORE_(i, at4, m, p) ({ bg_mask_i1 y_; memcpy(&y_, d + (i), 32); const bg_mask_i1 k_ = (at4), g_ = least ? y_ < m : y_ > m; p = BG_MASK_PICK1(g_, k_, p); m = BG_MASK_PICK1(g_, y_, m); })
static inline __attribute__((always_inline, unused)) BG_HERE_V3 void bg_extreme1(const bool least, const i64* d, i64 a, i64 b, i64* top, i64* at) {
  i64 t = *top, z = *at;
  if (b - a >= 12) { /* in front and behind the vectors cost about 35 clocks, as much as twelve elements one by one */
    const bg_mask_i1 first = { t, t, t, t };
    bg_mask_i1 m = first, p = { z, z, z, z }, n = m, q = p;
    const bg_mask_i1 four = { 0, 1, 2, 3 };
    bg_mask_i1 here = four + a;
    for (; a < b - 8; a += 8) { BG_MORE_(a, here, m, p); BG_MORE_(a + 4, here + 4, n, q); here += 8; }
    /* one to eight are left: the last eight */
    BG_MORE_(b - 8, four + (b - 8), m, p); BG_MORE_(b - 4, four + (b - 4), n, q);
    BG_BEYOND_(n, q, m, p);
    for (int k = 0; k < 4; k++) { const bool g = (least ? m[k] < t : m[k] > t) | ((m[k] == t) & (p[k] < z) & (t != first[0])); t = g ? m[k] : t; z = g ? p[k] : z; }
  } else for (; a < b; a++) { const i64 x = d[a]; const bool g = least ? x < t : x > t; t = g ? x : t; z = g ? a : z; }
  *top = t; *at = z;
}
typedef i32 bg_mask_w0 __attribute__((vector_size(16))), bg_mask_w1 __attribute__((vector_size(32)));
#define BG_MASK_MULU0(a, b) __builtin_ia32_pmuludq128((bg_mask_w0)(a), (bg_mask_w0)(b))
#define BG_MASK_MULU1(a, b) __builtin_ia32_pmuludq256((bg_mask_w1)(a), (bg_mask_w1)(b))
#define BG_MASK_MULU2(a, b) BG_MASK_MULU1(a, b)
#define BG_MASK_ANY0(m) __builtin_ia32_movmskpd((bg_mask_f0)(m))
#define BG_MASK_ANY1(m) __builtin_ia32_movmskpd256((bg_mask_f1)(m))
#define BG_MASK_ANY2(m) BG_MASK_ANY1(m)
#define BG_MASK_SQRT0(x) __builtin_ia32_sqrtpd(x)
#define BG_MASK_SQRT2(x) BG_MASK_SQRT1(x)
#define BG_MASK_SQRT1(x) __builtin_ia32_sqrtpd256(x)
#else
#define BG_MASK_MULU0(a, b) ((bg_mask_u0)(a) * (bg_mask_u0)(b)) /* both are below 2**32 */
#define BG_MASK_ANY0(m) ({ const bg_mask_i0 a_ = (m); (a_[0] | a_[1]) != 0; })
#define BG_MASK_SQRT0(v) BG_MASK_1(bg_mask_f0, v, sqrt(x))
#endif
/* The numbers p[i] with c[i] == -1 go to o[k], o[k + 1] ...; returns the new k. It writes up to o[k + n - 1]. Four at a time: the signs of c are the
   number of the permutation that moves the chosen ones to the front. */
#ifdef __x86_64__
typedef i32 bg_pack_w __attribute__((vector_size(32)));
static const bg_pack_w bg_packs[16] = {
#define BG_PACK_(a, b, c, d) { 2 * a, 2 * a + 1, 2 * b, 2 * b + 1, 2 * c, 2 * c + 1, 2 * d, 2 * d + 1 }
  BG_PACK_(0, 1, 2, 3), BG_PACK_(0, 1, 2, 3), BG_PACK_(1, 0, 2, 3), BG_PACK_(0, 1, 2, 3), BG_PACK_(2, 0, 1, 3), BG_PACK_(0, 2, 1, 3), BG_PACK_(1, 2, 0, 3), BG_PACK_(0, 1, 2, 3),
  BG_PACK_(3, 0, 1, 2), BG_PACK_(0, 3, 1, 2), BG_PACK_(1, 3, 0, 2), BG_PACK_(0, 1, 3, 2), BG_PACK_(2, 3, 0, 1), BG_PACK_(0, 2, 3, 1), BG_PACK_(1, 2, 3, 0), BG_PACK_(0, 1, 2, 3)
#undef BG_PACK_
};
static CY_UNUSED CY_V3 i64 bg_pack(void* restrict out, i64 k, const void* restrict from, const i64* restrict c, i64 n) {
  u64* o = out; const u64* p = from; i64 i = 0;
  for (; i + 4 <= n; i += 4) {
    bg_pack_w v; bg_mask_f1 m;
    memcpy(&v, p + i, 32); memcpy(&m, c + i, 32);
    const int bits = __builtin_ia32_movmskpd256(m);
    v = __builtin_ia32_permvarsi256(v, bg_packs[bits]);
    memcpy(o + k, &v, 32); k += __builtin_popcount((unsigned)bits);
  }
  for (; i < n; i++) { if (c[i]) o[k++] = p[i]; }
  return k;
}
#else
#define bg_pack(o, k, p, c, n) (k)
#endif
/* Which of two ways to do some rounds of a loop is faster, on this processor and with these numbers? Now and then two blocks next to each other are
   timed, one done in each way. The next time comes after 64 times as much time as that took: so the places where a program spends its time are
   looked at as often as they deserve, however many rounds they have, and what counts is the time that a way saves, not how often it is ahead.
   Threads may share it: then a decision comes a little earlier or later, and any decision gives the same results. */
typedef struct { u32 wait; bool plain, second; i64 score; u64 time, next; } BgPace;
#define BG_PACE_GET(p) __atomic_load_n(&(p), __ATOMIC_RELAXED)
#define BG_PACE_SET(p, v) __atomic_store_n(&(p), v, __ATOMIC_RELAXED)
CY_INLINE u64 bg_ticks(void) {
#if defined(__x86_64__)
  return __builtin_ia32_rdtsc();
#elif defined(__aarch64__)
  u64 t; __asm__ volatile("mrs %0, cntvct_el0" : "=r"(t)); return t;
#else
  struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (u64)t.tv_sec * 1000000000u + (u64)t.tv_nsec;
#endif
}
/* 1: in lanes, 0: one after the other; 3 and 2: the same, and it has to be timed */
CY_INLINE int bg_pace(BgPace* p, i64 rounds, i64 lanes) {
  if (rounds < lanes / 2) return 0;
  const u32 w = BG_PACE_GET(p->wait);
  if (CY_LIKELY(w != 0)) { BG_PACE_SET(p->wait, w - 1); return !BG_PACE_GET(p->plain); }
  if (rounds < lanes) return !BG_PACE_GET(p->plain);
  if (BG_PACE_GET(p->second)) return 2;
  const i64 rest = (i64)(BG_PACE_GET(p->next) - bg_ticks());
  if (rest > 0 && rest < 1ll << 44) { BG_PACE_SET(p->wait, 7); return !BG_PACE_GET(p->plain); }
  return 3;
}
static CY_UNUSED CY_COLD void bg_pace_note(BgPace* p, int way, u64 time, i64 rounds) {
  const i64 each = (i64)((time << 4) / (u64)(rounds > 0 ? rounds : 1)) + 1;
  if (way == 3) { BG_PACE_SET(p->time, (u64)each); BG_PACE_SET(p->second, true); return; }
  const i64 lanes = (i64)BG_PACE_GET(p->time), least = lanes < each ? lanes : each, score = BG_PACE_GET(p->score);
  i64 won = each - lanes; /* the computer may have done something else meanwhile: no single result counts too much */
  if (won > 2 * least) won = 2 * least;
  if (won < -2 * least) won = -2 * least;
  BG_PACE_SET(p->score, score - score / 4 + won);
  BG_PACE_SET(p->plain, score - score / 4 + won < 0);
  BG_PACE_SET(p->next, bg_ticks() + 4 * (u64)(lanes + each) * (u64)rounds);
  BG_PACE_SET(p->second, false);
}
/* x % n and x // n in a loop that leaves n alone, with one division in front of the loop (steady.rs). lim is 2**64 / n rounded down, or one
   less, and m = lim + 1 is above 2**64 / n by less than 1. For 0 <= x < lim the upper half of m * x is x // n: the product is too large by
   less than x / 2**64 < 1 / n, which does not reach the next whole number. For n = 1, 0 or below 0 lim is 0; then, and for all other x, the
   processor divides as usual. */
typedef struct { u64 m, lim; } BgInv;
CY_INLINE BgInv bg_inv(i64 n) {
  BgInv v = {0, 0};
  if (n > 1) { v.lim = ~0ull / (u64)n; v.m = v.lim + 1; }
  return v;
}
CY_INLINE u64 bg_upper(u64 a, u64 b) { return (u64)((unsigned __int128)a * b >> 64); }
CY_INLINE i64 bg_div_by(i64 x, i64 n, BgInv v, const CyLoc* loc) { return CY_LIKELY((u64)x < v.lim) && !BG_KNOWN(n) ? (i64)bg_upper(v.m, (u64)x) : cy_floordiv(x, n, loc); }
CY_INLINE i64 bg_mod_by(i64 x, i64 n, BgInv v, const CyLoc* loc) { return CY_LIKELY((u64)x < v.lim) && !BG_KNOWN(n) ? (i64)((u64)x - bg_upper(v.m, (u64)x) * (u64)n) : cy_mod(x, n, loc); }
CY_INLINE u64 bg_udiv_by(u64 x, u64 n, BgInv v, const CyLoc* loc) { return CY_LIKELY(x < v.lim) && !BG_KNOWN(n) ? bg_upper(v.m, x) : cy_udiv(x, n, loc); }
CY_INLINE u64 bg_umod_by(u64 x, u64 n, BgInv v, const CyLoc* loc) { return CY_LIKELY(x < v.lim) && !BG_KNOWN(n) ? x - bg_upper(v.m, x) * n : cy_umod(x, n, loc); }
/* A CRC of 32 bits, lowest bit first, over n bytes (linear.rs): eight rounds of `c = c >> 1 ^ (c & 1 ? P : 0)` for each byte. t: what eight rounds make of 0 to 255.
   A round is a product with x in the polynomials modulo x^32 + P, so 16 bytes may move on over the next ones with two products without carry, four times 16
   side by side; k: x^544, x^480, x^160 and x^96 modulo x^32 + P, with their bits in the opposite order. (Intel, "Fast CRC computation for generic polynomials
   using PCLMULQDQ".) Any P will do. A processor without that instruction takes the bytes one by one. */
#if defined(__x86_64__)
typedef long long BgCrc __attribute__((vector_size(16)));
/* 16 bytes, on demand with the bits of each byte in the opposite order */
__attribute__((target("pclmul,sse4.1,ssse3"))) static inline BgCrc bg_crc_next(const void* d, bool back) {
  typedef char B __attribute__((vector_size(16)));
  BgCrc x; memcpy(&x, d, 16);
  if (!back) return x;
  const BgCrc low = { 0x0f0f0f0f0f0f0f0fll, 0x0f0f0f0f0f0f0f0fll };
  const B turn = { 0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15 };
  return (BgCrc)__builtin_ia32_pshufb128(turn, (B)(x & low)) << 4 | (BgCrc)__builtin_ia32_pshufb128(turn, (B)(x >> 4 & low));
}
__attribute__((target("pclmul,sse4.1,ssse3"))) static inline BgCrc bg_crc_over(BgCrc x, BgCrc k, BgCrc next) {
  return (BgCrc)__builtin_ia32_pclmulqdq128(x, k, 0x00) ^ (BgCrc)__builtin_ia32_pclmulqdq128(x, k, 0x11) ^ next;
}
__attribute__((target("pclmul,sse4.1,ssse3"), noinline)) static CY_UNUSED i64 bg_crc_fold(u32 c, const u8* d, i64 n, const u64* k, u8* rest, bool back) {
  BgCrc p[4];
  for (int j = 0; j < 4; j++) p[j] = bg_crc_next(d + 16 * j, back);
  p[0] ^= (BgCrc){ (long long)c, 0 };
  const BgCrc far = { (long long)k[0], (long long)k[1] }, near = { (long long)k[2], (long long)k[3] };
  i64 i = 64;
  for (; n - i >= 64; i += 64) for (int j = 0; j < 4; j++) p[j] = bg_crc_over(p[j], far, bg_crc_next(d + i + 16 * j, back));
  for (int j = 1; j < 4; j++) p[0] = bg_crc_over(p[0], near, p[j]);
  for (; n - i >= 16; i += 16) p[0] = bg_crc_over(p[0], near, bg_crc_next(d + i, back));
  memcpy(rest, p, 16);
  return i;
}
#endif
/* The lowest w bits in the opposite order */
CY_INLINE u32 bg_turn(u32 x, int w) {
  x = (x & 0x55555555) << 1 | (x >> 1 & 0x55555555); x = (x & 0x33333333) << 2 | (x >> 2 & 0x33333333); x = (x & 0x0f0f0f0f) << 4 | (x >> 4 & 0x0f0f0f0f);
  return __builtin_bswap32(x) >> (32 - w);
}
/* back: a CRC with the highest bit first. In the opposite order of all bits, those of c (bg_turn) and those of each byte, it is one with the lowest bit first. */
static CY_UNUSED __attribute__((noinline)) u32 bg_crc(u32 c, const u8* d, i64 n, const u32* t, const u64* k, bool back) {
  i64 i = 0;
#if defined(__x86_64__)
  if (n >= 64 && cy_special & CY_HAS_CLMUL) {
    u8 rest[16];
    i = bg_crc_fold(c, d, n, k, rest, back);
    c = 0;
    for (int j = 0; j < 16; j++) c = c >> 8 ^ t[(c ^ rest[j]) & 255];
  }
#endif
  for (; i < n; i++) c = c >> 8 ^ t[(c ^ (back ? bg_turn(d[i], 8) : d[i])) & 255];
  return c;
}
/* The sum of from % u, (from + step) % u, (from + 2 * step) % u, ... for n numbers (remainders.rs), as Python's % for a divisor > 0: n a multiple of 64 and at
   most 2**36, 0 < u <= 2**25. The remainders of 64 neighbours advance side by side, each by step * 64 % u; 64 of them are below 2**31 together. The first 64
   come from one: those of 1, 2, 4 ... numbers plus the remainder of as many steps are the next ones. A function of its own, so that the short loops beside it
   keep their registers. */
static CY_UNUSED __attribute__((noinline)) i64 bg_remainders(i64 from, i64 step, i64 n, i64 u) {
  int32_t r[64];
  const int32_t w = (int32_t)u;
  int32_t x = from == (int32_t)from ? (int32_t)from % w : (int32_t)(from % u), one = step == 1 ? w != 1 : (int32_t)(step % u);
  if (x < 0) x += w;
  if (one < 0) one += w;
  r[0] = x;
  for (int m = 1; m < 64; m *= 2) {
    for (int k = 0; k < m; k++) { const int32_t y = r[k] + one; r[k + m] = y - (y >= w ? w : 0); }
    one += one; if (one >= w) one -= w;
  }
  const int32_t all = one;
  i64 sum = 0;
  for (; n > 0; n -= 64) {
    int32_t part = 0;
    for (int k = 0; k < 64; k++) { const int32_t y = r[k] + all; part += r[k]; r[k] = y - (y >= w ? w : 0); }
    sum += part;
  }
  return sum;
}
CY_INLINE i64 bg_shift(i64 n, i64 width, const CyLoc* loc) {
  if (CY_UNLIKELY((u64)n >= (u64)width)) cy_raise(CY_E_VALUE, loc, "shift count %lld out of range for a %lld-bit integer", (long long)n, (long long)width);
  return n;
}
/* s == a constant with these words, which is short */
CY_INLINE bool bg_str_is(CyS s, u64 a, u64 b) { return ((s.a ^ a) | (s.b ^ b)) == 0; }
/* s in a constant whose ASCII characters are the bits of lo and hi */
CY_INLINE bool bg_str_in(CyS s, u64 lo, u64 hi, CyS whole) {
  if (CY_LIKELY(s.b == CY_S_TAG(1))) return s.a < 128 && (s.a < 64 ? lo : hi) >> (s.a & 63) & 1;
  return cy_str_contains(whole, s);
}
/* a + b and a += b without a call when the result is short: that is how words are built */
#define BG_JOINED(a, b, otherwise) \
  if ((i64)(a.b & b.b) < 0) { \
    const u64 n_ = a.b >> 56 & 15, m_ = b.b & (u64)15 << 56; \
    if (n_ + (m_ >> 56) <= 15) { \
      const __uint128_t y_ = ((__uint128_t)(b.b & ~0ull >> 8) << 64 | b.a) << 8 * n_; \
      return CY_SS(a.a | (u64)y_, (a.b | (u64)(y_ >> 64)) + m_); \
    } \
  } \
  return otherwise(a, b);
CY_INLINE CyS bg_str_concat(CyS a, CyS b) { BG_JOINED(a, b, cy_str_concat) }
/* A text that grows by a character or a word at a time: it lies in a buffer (StrBuf in str.c), whose words `used` and `cap` are 24 and 16 bytes in front of
   the text. While it is the last one there and 16 more bytes have room, a short ASCII text is written behind it in two words; what lies behind the new end
   is written over later. Everything else goes through the function, and so do programs with threads, where the end is claimed in one step. */
CY_INLINE CyS bg_str_append(CyS a, CyS b) {
#ifndef CY_MT
  if ((i64)(a.b & b.b) >= 0 && a.b >> 62 == 1) { /* two short texts go on at once: most texts that grow are words, and those must not pay for the rest */
    if (CY_LIKELY((i64)b.b < 0 && !((b.a | b.b << 8) & CY_S_HIGH))) {
      char* const d_ = (char*)(uintptr_t)a.a;
      const i64 n_ = (i64)(a.b & CY_S_SIZE), m_ = (i64)(b.b >> 56 & 15), end_ = n_ + m_;
      i64 r_[2];
      memcpy(r_, d_ - CY_S_USED, 16);
      if (CY_LIKELY(r_[0] == n_ && n_ + 16 <= r_[1])) {
        memcpy(d_ + n_, &b.a, 8); memcpy(d_ + n_ + 8, &b.b, 8); memcpy(d_ - CY_S_USED, &end_, 8);
        return CY_SS(a.a, a.b + (u64)m_);
      }
    }
    return cy_str_append(a, b);
  }
#endif
  BG_JOINED(a, b, cy_str_append)
}
/* a += t[i]: one byte goes from text to text */
CY_INLINE CyS bg_str_append_at(CyS a, CyS t, i64 i, const CyLoc* loc) {
#ifndef CY_MT
  const i64 n = (i64)(a.b & CY_S_SIZE), more = n + 1;
  i64 r[2];
  if (CY_LIKELY(a.b >> 62 == 1 && !(t.b & ((u64)1 << 63 | CY_S_MANY << 36)) && (u64)i < (t.b & CY_S_SIZE))) {
    char* const d = (char*)(uintptr_t)a.a;
    memcpy(r, d - CY_S_USED, 16);
    if (CY_LIKELY(r[0] == n && n < r[1])) {
      d[n] = CY_S_PTR(t)[i];
      memcpy(d - CY_S_USED, &more, 8);
      return CY_SS(a.a, a.b + 1);
    }
  }
#endif
  return bg_str_append(a, cy_str_at(t, i, loc));
}
/* s[lo:hi]: a few bytes from the inside of a long ASCII text without a call; lo is 0 when it is not given */
CY_INLINE CyS bg_str_slice(CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  const u64 n = (u64)hi - (u64)lo;
  if (has & 2 && CY_LIKELY(!(s.b & ((u64)1 << 63 | CY_S_MANY << 36)) && n <= 15 && (u64)lo <= (s.b & CY_S_SIZE) - 16)) {
    const char *p = CY_S_PTR(s) + lo, *m = (const char*)cy_text_mask + 16 - n;
    u64 a, b, x, y;
    memcpy(&a, p, 8); memcpy(&b, p + 8, 8); memcpy(&x, m, 8); memcpy(&y, m + 8, 8);
    return CY_SS(a & x, (b & y) | CY_S_TAG(n));
  }
  return cy_str_slice(s, lo, hi, 1, has, loc);
}
/* The same for a piece that is only looked up in a table: a long one from the inside of a long ASCII text stays a view of its bytes (cgen/keys.rs) */
CY_INLINE CyS bg_str_view(CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  const u64 n = (u64)hi - (u64)lo, size = s.b & CY_S_SIZE;
  if (has & 2 && n > 15 && n < size && !(s.b & ((u64)1 << 63 | CY_S_MANY << 36)) && (u64)lo <= size - n) return CY_SL(CY_S_PTR(s) + lo, n);
  return bg_str_slice(s, lo, hi, has, loc);
}
/* a += s[lo:hi]: the bytes go from text to text without an object for the slice */
CY_INLINE CyS bg_str_append_part(CyS a, CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  return cy_str_keep(bg_str_append(a, bg_str_view(s, lo, hi, has, loc))); /* the result is the slice when a is empty */
}
/* The same in a loop where the text and the length n of the pieces stay the same: the masks for the first n of 16 bytes, and how many places in
   the text have 16 bytes behind them; 0 when this is not for short pieces of a long ASCII text. */
typedef struct BgWidth { u64 x, y, tag, places; } BgWidth;
CY_INLINE BgWidth bg_width(CyS s, i64 n) {
  BgWidth w = { 0, 0, 0, 0 };
  const u64 size = s.b & CY_S_SIZE;
  if ((s.b & ((u64)1 << 63 | CY_S_MANY << 36)) || (u64)n > 15 || size < 16) return w;
  const char* m = (const char*)cy_text_mask + 16 - n;
  memcpy(&w.x, m, 8); memcpy(&w.y, m + 8, 8);
  w.tag = CY_S_TAG(n);
  w.places = size - 15;
  return w;
}
CY_INLINE CyS bg_piece_at(BgWidth w, CyS s, i64 lo) {
  const char* p = CY_S_PTR(s) + lo;
  u64 a, b;
  memcpy(&a, p, 8); memcpy(&b, p + 8, 8);
  return CY_SS(a & w.x, (b & w.y) | w.tag);
}
/* s and lo are variables. hi is lo + n, which is inside of the text here and cannot be too large for a number. */
#define bg_str_piece(w, s, lo, hi, has, loc) (CY_LIKELY((u64)(lo) < (w).places) ? bg_piece_at(w, s, lo) : bg_str_view(s, lo, hi, has, loc))
/* The bytes of s[lo:hi] when s is ASCII and the numbers are inside of it: how many, and from which one on; otherwise -1 */
CY_INLINE i64 bg_slice_bytes(CyS s, i64* lo, i64 hi, int has) {
  const u64 size = (u64)cy_s_size(s);
  if (!(has & 1)) *lo = 0;
  if (!(has & 2)) hi = (i64)size;
  return CY_LIKELY(cy_s_ascii(s) && (u64)hi <= size && (u64)*lo <= (u64)hi) ? hi - *lo : -1;
}
/* s[lo:hi] at the end of a text that is being put together: nobody needs an object for it */
CY_INLINE void bg_sb_slice(CySB* sb, CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  i64 from = lo;
  const i64 n = bg_slice_bytes(s, &from, hi, has);
  if (n >= 0) cy_sb_lit(sb, CY_S_DATA(s) + from, n); else cy_sb_str(sb, cy_str_slice(s, lo, hi, 1, has, loc));
}
CY_INLINE void bg_pieces_slice(CyListStr* l, CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  i64 from = lo;
  const i64 n = bg_slice_bytes(s, &from, hi, has);
  if (n >= 0) cy_pieces_add(l, CY_S_DATA(s) + from, n); else cy_pieces_put(l, cy_str_slice(s, lo, hi, 1, has, loc));
}
/* Is the ASCII character c, which is not 0, part of a short text? Its unused bytes are 0 and its last one is above 127. */
CY_INLINE bool bg_short_has(CyS s, u64 c) {
  const u64 ones = 0x0101010101010101ull, x = s.a ^ c * ones, y = s.b ^ c * ones;
  return (((x - ones) & ~x) | ((y - ones) & ~y)) & CY_S_HIGH;
}
/* c in s, s.replace(c, to), s.strip(c) for such a character. Most texts have nothing to replace and nothing to strip. */
CY_INLINE bool bg_str_has(CyS s, u64 c) { return cy_s_short(s) ? bg_short_has(s, c) : cy_str_contains(s, cy_s_char((u8)c)); }
CY_INLINE CyS bg_str_replace(CyS s, u64 c, CyS to, i64 max) {
  return cy_s_short(s) && !bg_short_has(s, c) ? s : cy_str_replace(s, cy_s_char((u8)c), to, max);
}
CY_INLINE CyS bg_str_strip_one(CyS s, u64 c, int sides) {
  const i64 n = cy_s_size(s);
  return n && (!(sides & 1) || cy_s_byte(s, 0) != c) && (!(sides & 2) || cy_s_byte(s, n - 1) != c) ? s : cy_str_strip(s, cy_s_char((u8)c), sides);
}
/* s.strip(): no character from 33 to 127 is white space */
/* The same for a text with spaces at its ends: in ASCII they are found byte by byte, and what is left is cut out like a slice */
static __attribute__((unused, noinline)) CyR bg_str_strip_ends(u64 a, u64 b, int sides) {
  const CyS s = CY_SS(a, b);
  if (!cy_s_ascii(s)) return cy_r(cy_str_strip(s, CY_S_NONE, sides));
#define BG_SPACE(c) ({ const u8 c_ = (c); c_ == 32 || (u8)(c_ - 9) < 5 || (u8)(c_ - 28) < 4; })
  i64 lo = 0, hi = cy_s_size(s);
  if (sides & 1) while (lo < hi && BG_SPACE(cy_s_byte(s, lo))) lo++;
  if (sides & 2) while (lo < hi && BG_SPACE(cy_s_byte(s, hi - 1))) hi--;
#undef BG_SPACE
  if (!cy_s_short(s)) return cy_r(bg_str_slice(s, lo, hi, 3, NULL));
  if (lo == hi) return cy_r(CY_S_EMPTY);
  const int n = (int)(hi - lo);
  __uint128_t w = ((__uint128_t)(b & ~0ull >> 8) << 64 | a) >> 8 * lo;
  w &= ~(__uint128_t)0 >> 8 * (16 - n);
  return cy_r(CY_SS((u64)w, (u64)(w >> 64) | CY_S_TAG(n)));
}
CY_INLINE CyS bg_str_strip(CyS s, int sides) {
  const i64 n = cy_s_size(s);
  return n && (!(sides & 1) || (u8)(cy_s_byte(s, 0) - 33) < 95) && (!(sides & 2) || (u8)(cy_s_byte(s, n - 1) - 33) < 95) ? s : cy_s(bg_str_strip_ends(s.a, s.b, sides));
}
/* s[lo:hi].strip(): what is left is cut out of s */
CY_INLINE CyS bg_str_strip_part(int sides, CyS s, i64 lo, i64 hi, int has, const CyLoc* loc) {
  return cy_str_keep(bg_str_strip(bg_str_view(s, lo, hi, has, loc), sides));
}
/* s.endswith(a constant of 1 to 15 bytes): its words, without the length in b, and n */
CY_INLINE bool bg_str_ends(CyS s, u64 a, u64 b, int n) {
  __uint128_t x;
  const int more = (int)cy_s_size(s) - n;
  if ((i64)s.b < 0) {
    if (more < 0) return false;
    x = ((__uint128_t)(s.b & ~0ull >> 8) << 64 | s.a) >> 8 * more;
  } else {
    u64 v[2];
    memcpy(v, CY_S_PTR(s) + (s.b & CY_S_SIZE) - 16, 16);
    x = ((__uint128_t)v[1] << 64 | v[0]) >> 8 * (16 - n);
  }
  return (((u64)x ^ a) | ((u64)(x >> 64) ^ b)) == 0;
}
/* s.startswith(a constant of up to 15 bytes, none of them 0): its words, and masks for its bytes in them */
CY_INLINE bool bg_str_starts(CyS s, u64 a, u64 b, u64 m, u64 k) {
  u64 x = s.a, y = s.b;
  if ((i64)s.b >= 0) { memcpy(&x, CY_S_PTR(s), 8); if (k) memcpy(&y, CY_S_PTR(s) + 8, 8); }
  return (((x ^ a) & m) | ((y ^ b) & k)) == 0;
}
/* s.startswith(p) */
CY_INLINE bool bg_str_startswith(CyS s, CyS p) {
  if ((i64)(s.b & p.b) >= 0) return cy_str_startswith(s, p);
  const int n = (int)(p.b >> 56 & 15);
  const __uint128_t x = (__uint128_t)(s.b ^ p.b) << 64 | (s.a ^ p.a);
  return n <= (int)(s.b >> 56 & 15) && !(x << 8 << 8 * (15 - n)); /* only the first n bytes are left */
}
/* `for c in s`: the character at offset *i of the bytes d of s */
CY_INLINE CyS bg_str_next(CyS s, const char* d, i64* i) {
  const u8 c = (u8)d[*i];
  if (CY_LIKELY(c < 128)) { ++*i; return cy_s_char(c); }
  const CyS r = cy_str_from(s, *i);
  *i += (i64)(r.b >> 56 & 15);
  return r;
}
/* `is`, and a number that differs for texts that are not the same */
CY_INLINE bool bg_same_text(CyS a, CyS b) { return ((a.a ^ b.a) | (a.b ^ b.b)) == 0; }
CY_INLINE i64 bg_text_id(CyS s) { return (i64)((cy_s_short(s) ? cy_mix(s.a) ^ s.b : s.a) >> 1); }
/* s == a constant of n > 15 bytes */
CY_INLINE bool bg_str_eq_lit(CyS a, const char* s, i64 n) { return (i64)a.b >= 0 && (i64)(a.b & CY_S_SIZE) == n && memcmp(CY_S_PTR(a), s, (size_t)n) == 0; }
/* s[i] == a constant character of ASCII, and ord(s[i]) */
CY_INLINE bool bg_str_at_is(CyS s, i64 i, char c, const CyLoc* loc) {
  const i64 x = cy_s_ascii_at(s, i);
  if (CY_LIKELY(x >= 0)) return x == c;
  const CyS t = cy_str_char_slow(s, i, loc);
  return t.b == CY_S_TAG(1) && t.a == (u8)c;
}
CY_INLINE i64 bg_ord_at(CyS s, i64 i, const CyLoc* loc) {
  const i64 x = cy_s_ascii_at(s, i);
  return CY_LIKELY(x >= 0) ? x : cy_ord(cy_str_char_slow(s, i, loc), loc);
}
/* The same for a text that is nearly always one ASCII character */
CY_INLINE i64 bg_ord(CyS s, const CyLoc* loc) { return CY_LIKELY(s.b == CY_S_TAG(1)) ? (i64)s.a : cy_ord(s, loc); }
/* isdigit(), isalpha(), isalnum(), isspace(), isupper(), islower() of an ASCII character */
CY_INLINE bool bg_ascii_is(u32 c, int what) {
  const bool digit = c - '0' < 10, letter = (c | 32) - 'a' < 26;
  return what == 0 ? digit : what == 1 ? letter : what == 2 ? digit || letter : what == 3 ? c == ' ' || c - 9 < 5 || c - 28 < 4 : what == 4 ? c - 'A' < 26 : c - 'a' < 26;
}
CY_INLINE bool bg_text_is(CyS s, int what) { return CY_LIKELY(s.b == CY_S_TAG(1)) ? bg_ascii_is((u32)s.a, what) : cy_str_is(s, what); }
CY_INLINE bool bg_code_is(i64 c, int what, const CyLoc* loc) { return CY_LIKELY(c < 128) ? bg_ascii_is((u32)c, what) : cy_str_is(cy_chr(c, loc), what); }
/* Where a loop goes on that only skips characters (skip.rs): the first index from i on, below n, whose character is not in the class; lo and hi are its
   bits for the characters below 64 and the others. Only in texts of ASCII characters that are not short; else i stays, and the loop goes step by step.
   The class once more as at most 4 ranges for the vectors: first character << 8 | length - 1; not: these are the characters that end it. */
#define BG_LEAST(a, b) ({ const i64 p_ = (a), q_ = (b); p_ < q_ ? p_ : q_; })
typedef u8 BgBytes __attribute__((vector_size(16), aligned(1), may_alias));
typedef char BgMask __attribute__((vector_size(16)));
CY_INLINE i64 bg_run(CyS s, i64 i, i64 n, u64 lo, u64 hi, int count, bool not, u32 r0, u32 r1, u32 r2, u32 r3) {
  if ((i64)s.b < 0 || CY_S_CONT(s.b)) return i;
  const i64 size = (i64)(s.b & CY_S_SIZE);
  if (n > size) n = size;
  if ((u64)i >= (u64)n) return i;
  const u8* const p = (const u8*)CY_S_PTR(s);
#define BG_IN(c) (((c) < 64 ? lo : hi) >> ((c) & 63) & 1)
#if defined(__SSE2__)
  if (count) {
    if (!not && !BG_IN(p[i])) return i; /* runs of a small class are often short */
    while (i + 16 <= size) {
      const BgBytes v = *(const BgBytes*)(p + i);
#define BG_RANGE(r) ((BgBytes)((BgBytes)(v - (u8)(r >> 8)) <= (u8)r))
      BgBytes m = BG_RANGE(r0);
      if (count > 1) m |= BG_RANGE(r1);
      if (count > 2) m |= BG_RANGE(r2);
      if (count > 3) m |= BG_RANGE(r3);
#undef BG_RANGE
      const u32 in = (u32)__builtin_ia32_pmovmskb128((BgMask)m), end = not ? in : in ^ 0xffff;
      if (end) { i += __builtin_ctz(end); return i < n ? i : n; }
      i += 16;
    }
    if (i >= n) return n;
  }
#endif
  while (i < n && BG_IN(p[i])) i++;
#undef BG_IN
  return i;
}
/* A text of a table that the compiler made, in which every one has a place of its own (tight.rs, text_table): is s among them? */
typedef struct BgTwo { u64 a, b; } BgTwo;
CY_INLINE bool bg_in_table(CyS s, const BgTwo* t, u64 m, int shift) {
  const BgTwo e = t[(s.a ^ s.b * 0x9fb21c651e98df25ull) * m >> shift];
  return ((e.a ^ s.a) | (e.b ^ s.b)) == 0;
}
/* Comparisons with a text of one ASCII character c. UTF-8 keeps the order of the characters, so the first byte decides. */
CY_INLINE bool bg_text_lt(CyS s, u8 c) { return s.b == CY_S_TAG(0) || cy_s_byte(s, 0) < c; }
CY_INLINE bool bg_text_le(CyS s, u8 c) { return bg_text_lt(s, c) || (s.b == CY_S_TAG(1) && s.a == c); }
/* Is c an ASCII character whose bit is set? lo: the characters below 64, hi: the others */
CY_INLINE bool bg_ascii_in(i64 c, u64 lo, u64 hi) {
  if (!hi) return (u64)c < 64 && (lo >> c & 1);
  if (!lo) return (u64)(c - 64) < 64 && (hi >> (c - 64) & 1);
  return (u64)c < 128 && ((c < 64 ? lo : hi) >> (c & 63) & 1);
}
CY_INLINE i64 bg_iabs(i64 v, const CyLoc* loc) { return v < 0 ? CY_SUB(0, v, loc) : v; }
static CY_UNUSED i64 bg_powmod(i64 b, i64 e, i64 m, const CyLoc* loc) {
  if (m == 0) cy_raise(CY_E_VALUE, loc, "pow() 3rd argument cannot be 0");
  if (m == 1 || m == -1) return 0;
  __int128 r = 1, x = cy_mod(b, m, loc);
  u64 n = (u64)e;
  if (e < 0) { /* pow(b, -1, m): the number that gives 1 with b */
    __int128 p = m, q = x, s = 0, t = 1;
    while (q) { const __int128 k = p / q, u = p - k * q, v = s - k * t; p = q; q = u; s = t; t = v; }
    if (p != 1 && p != -1) cy_raise(CY_E_VALUE, loc, "base is not invertible for the given modulus");
    x = p < 0 ? -s : s;
    n = -(u64)e;
  }
  for (; n; n >>= 1) { if (n & 1) r = r * x % m; x = x * x % m; }
  return cy_mod((i64)(r % m), m, loc);
}
static CY_UNUSED u64 bg_f2u(f64 v, const CyLoc* loc) {
  if (!(v > -1.0 && v < 18446744073709551616.0)) cy_bad_f2i(v, loc); /* the same words as for all other types */
  return (u64)v;
}
#include <stdio.h>
/* Programs compiled with CYPRA_LISTS=check: something that the compiler concluded about a list is not true, see cgen/inside.rs */
CY_COLD static CY_UNUSED CY_NORET void bg_wrong_list(const CyLoc* loc) {
  cy_out_flush();
  fprintf(stderr, "cypra: the compiler is wrong about the list at %s:%d:%d\n", loc->file, loc->line, loc->col);
  cy_exit(97);
}
/* The same for numbers: the result of an addition fits, a place is inside of its list */
#define BG_SURE(op, T, a, b, loc) ({ T r_; if (CY_UNLIKELY(__builtin_##op##_overflow(a, b, &r_))) bg_wrong_list(loc); r_; })
static CY_UNUSED i64 bg_sure_index(i64 i, i64 len, const CyLoc* loc) { if ((u64)i >= (u64)len) bg_wrong_list(loc); return i; }
/* A list on the stack must not be used any more when its function has ended. */
static CY_UNUSED void bg_wipe_list(void* list) { CyListU8* l = list; l->data = (u8*)8; CY_SET_LEN(l, -1); }
static CY_UNUSED void bg_err(const char* p, i64 n) { cy_out_flush(); fwrite(p, 1, (size_t)n, stderr); fflush(stderr); }
/* `x ** 0.5`: the square root, which is rounded correctly (pow is not always: 1 of 1200 results has another last digit). As with pow the
   root of -0.0 is 0.0 and that of -inf is inf. */
CY_INLINE f64 bg_froot(f64 a, const CyLoc* loc) {
  if (CY_UNLIKELY(a < 0)) {
    if (a > -INFINITY) cy_raise(CY_E_VALUE, loc, "a negative number cannot be raised to a fractional power");
    return INFINITY;
  }
  return sqrt(a + 0.0);
}
/* The same digits wherever the exponent comes from: a constant 2, 0.5 or -1 is translated (by us or by gcc) to a product, a root, a quotient. */
/* As in Python, a power of finite numbers that is too large for a float raises, although a product written with * is inf. */
static CY_UNUSED __attribute__((cold, noinline)) f64 bg_pow_large(f64 r, f64 a, f64 b, const CyLoc* loc) {
  if (fabs(a) < INFINITY && fabs(b) < INFINITY) cy_raise(CY_E_OVERFLOW, loc, "(34, 'Numerical result out of range')");
  return r;
}
CY_INLINE f64 bg_powered(f64 r, f64 a, f64 b, const CyLoc* loc) { return CY_UNLIKELY(fabs(r) == INFINITY) ? bg_pow_large(r, a, b, loc) : r; }
CY_INLINE f64 bg_square(f64 a, const CyLoc* loc) { const f64 r = a * a; return CY_UNLIKELY(r == INFINITY) ? bg_pow_large(r, a, 2, loc) : r; }
/* bg_fpow_f32: for f32, which has no counterpart in Python: what is too large is inf */
static CY_UNUSED f64 bg_fpow_f32(f64 a, f64 b, const CyLoc* loc) {
  if (b == 2) return a * a;
  if (b == 0.5) return bg_froot(a, loc);
  if (b == -1 && a != 0) return 1 / a;
  if (a == 0 && b < 0 && b > -INFINITY) cy_raise(CY_E_ZERODIV, loc, "0.0 cannot be raised to a negative power");
  if (a < 0 && b != floor(b) && a > -INFINITY && fabs(b) < INFINITY) cy_raise(CY_E_VALUE, loc, "a negative number cannot be raised to a fractional power");
  return pow(a, b);
}
static CY_UNUSED f64 bg_fpow(f64 a, f64 b, const CyLoc* loc) { return bg_powered(bg_fpow_f32(a, b, loc), a, b, loc); }
/* base ** n where a float is wanted, as Python has it: the exact int as a float, or a power of floats when n is negative. Beyond 128 bits the
   exact int is not there, and the power of floats is the nearest or the one beside it. */
static CY_UNUSED f64 bg_ipow_big(i64 base, i64 n, const CyLoc* loc) {
  if (n < 0) return bg_fpow((f64)base, (f64)n, loc);
  __int128 r = 1, b = base;
  bool fits = true, over = false;
  for (i64 k = n; k && fits; k >>= 1) {
    if (k & 1) fits = !over && !__builtin_mul_overflow(r, b, &r);
    if (k > 1) over |= __builtin_mul_overflow(b, b, &b);
  }
  if (fits) return (f64)r;
  const f64 x = pow((f64)base, (f64)n);
  if (x - x != 0) cy_raise(CY_E_OVERFLOW, loc, "int too large to convert to float");
  return x;
}
CY_INLINE f64 bg_ipow_float(i64 base, i64 n, const CyLoc* loc) {
  i64 r;
  if (__builtin_constant_p(n) && n == 2 && CY_LIKELY(!__builtin_mul_overflow(base, base, &r))) return (f64)r;
  return bg_ipow_big(base, n, loc);
}
/* Exact comparison of an int with a float; op: 0 ==, 1 !=, 2 <, 3 <=, 4 >, 5 >=. */
static CY_UNUSED bool bg_cmp_if(i64 a, f64 b, int op) {
  if (b != b) return op == 1;
  int c;
  if (b >= 9223372036854775808.0) c = -1;
  else if (b < -9223372036854775808.0) c = 1;
  else {
    i64 t = (i64)b;
    f64 rest = b - (f64)t;
    c = a < t ? -1 : a > t ? 1 : rest > 0 ? -1 : rest < 0 ? 1 : 0;
  }
  return op == 0 ? c == 0 : op == 1 ? c != 0 : op == 2 ? c < 0 : op == 3 ? c <= 0 : op == 4 ? c > 0 : c >= 0;
}
CY_INLINE i64 bg_range_len(i64 lo, i64 hi, i64 st) {
  if (st > 0) return lo < hi ? (hi - lo - 1) / st + 1 : 0;
  return lo > hi ? (lo - hi - 1) / (st == INT64_MIN ? INT64_MAX : -st) + 1 : 0;
}
/* resumes a generator with an exception: it is raised where the generator waits */
CY_COLD CY_NORET static CY_UNUSED void bg_iter_raise(CyExc** p) { CyExc* x = *p; *p = NULL; cy_throw(x, NULL); }
#define bg_depth (cy_th.show_depth)
/* list a sorted by the keys b with the function `sort`. A comparison may run code of the program that changes the list; places behind its new end
   stay empty then, as everywhere. */
#define BG_SORT_BY(sort, a, b, reverse, loc) do { \
    const i64 n_ = CY_LEN(a); \
    void* const d_ = (void*)(a)->data; \
    if (n_ != CY_LEN(b)) cy_raise(CY_E_VALUE, loc, "list modified during sort"); \
    sort((a)->data, (b)->data, n_, reverse); \
    if (CY_UNLIKELY(CY_LEN(a) != n_ || (void*)(a)->data != d_)) { \
      if (CY_LEN(a) < n_ && (void*)(a)->data == d_) memset((void*)((a)->data + CY_LEN(a)), 0, (size_t)(n_ - CY_LEN(a)) * sizeof *(a)->data); \
      cy_raise(CY_E_VALUE, loc, "list modified during sort"); \
    } \
  } while (0)
/* A place that nobody else reads from gets another text, see cy_replaced() */
#define BG_LARGE (32 << 10)
CY_INLINE void bg_text_replaced(CyS old, CyS now, u64 since) {
  const bool x = (i64)old.b >= 0 && cy_s_size(old) > BG_LARGE, y = (i64)now.b >= 0 && cy_s_size(now) > BG_LARGE;
  if (CY_UNLIKELY(x | y)) cy_replaced(x ? CY_S_PTR(old) : NULL, y ? CY_S_PTR(now) : NULL, since);
}
/* A constant list in a table of such lists */
typedef struct BgRow { const void* p; i64 n; } BgRow;
/* A function that makes several passes over a tree at once only notes a failure; the pass it belongs to then runs again by itself and raises the
   error (cgen/fuse.rs). */
static CY_UNUSED bool bg_failed;
#define BG_QADD(a, b) ({ i64 r_; if (CY_UNLIKELY(__builtin_add_overflow((i64)(a), (i64)(b), &r_))) bg_failed = true; r_; })
#define BG_QSUB(a, b) ({ i64 r_; if (CY_UNLIKELY(__builtin_sub_overflow((i64)(a), (i64)(b), &r_))) bg_failed = true; r_; })
#define BG_QMUL(a, b) ({ i64 r_; if (CY_UNLIKELY(__builtin_mul_overflow((i64)(a), (i64)(b), &r_))) bg_failed = true; r_; })
CY_INLINE i64 bg_quiet_f2i(f64 v) {
  if (CY_LIKELY(v >= -0x1p63 && v < 0x1p63)) return (i64)v;
  bg_failed = true;
  return 0;
}
/* int(b"..."): a few digits and nothing else, as nearly always, without a text */
static inline CY_UNUSED i64 bg_bytes_int(const u8* p, i64 n, const CyLoc* loc) {
  if (CY_LIKELY((u64)n - 1 < 18)) {
    u64 v = 0;
    for (i64 i = 0;;) {
      const u32 d = (u32)p[i] - '0';
      if (CY_UNLIKELY(d > 9)) break;
      v = v * 10 + d;
      if (++i == n) return (i64)v;
    }
  }
  return cy_parse_int(cy_number_view(p, n, 10, loc), 10, loc);
}
#include "ahead.h"
/* The next values of `x = (x * A + C) % M`, made ahead, see cgen/congruent.rs. v: pairs of a value (upper half) and the one that follows it, all of
   them true; at: the next one to take. While `from` is not 0 no values are made ahead: that would be work for nothing in loops of a few rounds, and when two
   streams take turns with one table. It begins again at a value whose product with a large number is that high (one of 256, later of 2048):
   nothing is counted, a counter in memory would be slower than the whole calculation. */
#define BG_RING 64
typedef struct { u32 at, n, from, back; u64 v[BG_RING]; } BgRing; /* at <= BG_RING; the part of v behind `at` always has its values */
#define BG_RING_STATIC { BG_RING, 0, ~0u << 24, 8, { 0 } }
CY_INLINE void bg_ring_new(BgRing* r) { r->at = BG_RING; r->n = 0; r->from = ~0u << 24; r->back = 8; }
/* x < m <= 2^24. a and c: the constants for 1, 2, ... BG_RING steps, all below m. Every p is a whole number below 2^49, so exact; the factor is 1 / m and
   2^-51 of it more, enough for the three roundings, and p / m, which is at least 1 / m away from the next whole number, does not reach that one. */
static CY_UNUSED __attribute__((noinline)) i64 bg_ring_more(BgRing* r, u64 x, u32 m, const f64* restrict a, const f64* restrict c) {
  if (r->n && r->at != BG_RING) { /* left in the middle */
    r->back = r->back < 11 ? r->back + 3 : 11; r->from = ~0u << (32 - r->back); r->n = 0; r->at = BG_RING;
    return -1;
  }
  const u32 n = !r->n ? 8 : r->n < BG_RING / 4 ? r->n * 4 : BG_RING;
  const f64 z = (f64)(i32)x, d = m, inv = 1.0 / d * (1 + 0x1p-51);
  i32 t[BG_RING + 1]; t[0] = (i32)x;
  for (u32 i = 0; i < n; i++) { const f64 p = a[i] * z + c[i]; t[i + 1] = (i32)(p - (f64)(i32)(p * inv) * d); }
  u64* const v = r->v + (BG_RING - n);
  for (u32 i = 0; i < n; i++) v[i] = (u64)(u32)t[i] << 32 | (u32)t[i + 1];
  if (n == BG_RING) r->back = 8;
  r->n = n; r->from = 0; r->at = BG_RING - n + 1;
  return t[1];
}
/* The value after x, or -1: compute it. The program may set x to any value at any time, also again and again to one that the table has: so `at` is compared
   with the size, a last pair that never fits does not exist. */
CY_INLINE i64 bg_ring_next(BgRing* r, u64 x, u32 m, const f64* a, const f64* c) {
  if ((u32)x * 2654435769u < r->from) return -1;
  const u32 k = r->at;
  if (CY_LIKELY(k < BG_RING)) { const u64 e = r->v[k]; if (CY_LIKELY(e >> 32 == x)) { r->at = k + 1; return (u32)e; } }
  return x < m ? bg_ring_more(r, x, m, a, c) : -1;
}
/* A table that all functions share: not when there are threads, which would take it from each other */
#ifdef CY_MT
#define BG_RING_SHARED(r, x, m, a, c) (-1)
#else
#define BG_RING_SHARED(r, x, m, a, c) bg_ring_next(r, x, m, a, c)
#endif

#endif
