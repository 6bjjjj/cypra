/* list[T]. Parameters: L (struct typedef'd with CY_LIST_FIELDS(T)), T, L_TID, B_TID (buffer type id), L_HASPTR (0/1),
   optional L_EQ(a, b) and L_LT(a, b) (strict less-than).
   data points 8 bytes into its buffer object; NULL while the capacity is 0. With L_HASPTR the slots beyond the length are zero.
   L_EQ and L_LT may run user code that throws or changes the list: loops reload data and length after each call.
   Searching, comparing and sorting scalars is faster when L_EQ(a, b) and L_LT(a, b) are written as (a == b) and (a < b). */
#include "sortkey.h" /* only the macros it shares with this file */

#ifndef CY_LIST_COMMON_
#define CY_LIST_COMMON_
#define CY_LIST_MAX_BYTES ((i64)1 << 47) /* more than any address space gives us; keeps size arithmetic exact */

/* Index >= i of the first element equal to *value, or -1: four vectors at a time */
#define CY_SCAN_(E) \
  typedef E CyVec_##E __attribute__((vector_size(16), aligned(sizeof(E)), may_alias)); \
  static CY_FN i64 cy_scan_##E(const void* data, i64 i, i64 n, const void* value) { \
    enum { W = 16 / sizeof(E) }; \
    const E* d = data; \
    E v; \
    memcpy(&v, value, sizeof v); \
    const CyVec_##E all = v - (CyVec_##E){ 0 }; \
    for (; n - i >= 4 * W; i += 4 * W) { \
      const CyVec_##E* p = (const CyVec_##E*)(d + i); \
      __typeof__(all == all) hit = (p[0] == all) | (p[1] == all) | (p[2] == all) | (p[3] == all); \
      u64 bits[2]; \
      memcpy(bits, &hit, 16); \
      if (bits[0] | bits[1]) break; \
    } \
    for (; i < n; i++) if (d[i] == v) return i; \
    return -1; \
  }
CY_SCAN_(u8) CY_SCAN_(i8) CY_SCAN_(u16) CY_SCAN_(i16) CY_SCAN_(u32) CY_SCAN_(i32) CY_SCAN_(u64) CY_SCAN_(i64) CY_SCAN_(f32) CY_SCAN_(f64)
#undef CY_SCAN_
#define CY_SCAN(T) _Generic(*(T*)0, i8: cy_scan_i8, i16: cy_scan_i16, u16: cy_scan_u16, i32: cy_scan_i32, u32: cy_scan_u32, \
  i64: cy_scan_i64, u64: cy_scan_u64, f32: cy_scan_f32, f64: cy_scan_f64, default: cy_scan_u8)
#endif

#define L_(name) CY_CAT(L, _##name)

/* ------------------------------------------------------------------ allocation */

static inline CY_FN size_t L_(bytes_)(i64 n, const CyLoc* loc) {
  if (CY_UNLIKELY(n > CY_LIST_MAX_BYTES / (i64)sizeof(T))) cy_raise(CY_E_MEMORY, loc, "list of %lld elements is too large", (long long)n);
  return 8 + (size_t)n * sizeof(T);
}
static inline CY_FN void L_(copy_)(T* dst, T const* src, i64 n) { if (n > 0) memcpy(dst, src, (size_t)n * sizeof(T)); }
static inline CY_FN void L_(move_)(T* dst, T const* src, i64 n) { if (n > 0) memmove(dst, src, (size_t)n * sizeof(T)); }
/* Sets the length after a removal; [n, old) are the vacated slots. */
static inline CY_FN void L_(shrink_)(L* l, i64 n, i64 old) {
  if (L_HASPTR && n < old) memset(l->data + n, 0, (size_t)(old - n) * sizeof(T));
  CY_SET_LEN(l, n);
}

/* Empty list with room for cap elements */
static inline CY_FN L* L_(make_)(i64 cap, const CyLoc* loc) {
  L* l = cy_alloc(sizeof(L), L_TID);
  if (cap > 0) {
    size_t bytes = L_(bytes_)(cap, loc);
    char* buf = cy_alloc(bytes, B_TID);
    size_t slot = bytes <= 1024 ? cy_class_size(cy_size_class(bytes)) : cy_usable_size(buf); /* the same, without a call */
    l->data = (T*)(buf + 8);
    CY_SET_CAP(l, (slot - 8) / sizeof(T));
  }
  return l;
}
static inline CY_FN L* L_(new)(i64 cap) { return L_(make_)(cap, NULL); }

/* A new list of n elements that get their values next. Few plain ones lie behind the header in one object: half the work for the allocator, and less to clear
   and to mark. They begin like the first elements on the stack (BG_OWN), so a list that grows leaves them behind: that must not be much. */
#define CY_WHOLE_MOST 256
static inline CY_FN L* L_(whole_)(i64 n) {
  if (L_HASPTR || n <= 0 || n > (i64)(CY_WHOLE_MOST / sizeof(T))) { L* r = L_(new)(n); CY_SET_LEN(r, n > 0 ? n : 0); return r; }
  const size_t bytes = CY_WHOLE_AT + (size_t)n * sizeof(T);
  L* l = cy_alloc(bytes, L_TID);
  CY_UNLOCK(l, cy_class_size(cy_size_class(bytes))); /* unlike other objects with this header, it uses its whole slot */
  *(CyObj*)(l + 1) = (CyObj){ B_TID, CY_FIRST };
  l->data = (T*)(void*)((char*)l + CY_WHOLE_AT);
  CY_SET_LEN(l, n);
  CY_SET_CAP(l, (cy_class_size(cy_size_class(bytes)) - CY_WHOLE_AT) / sizeof(T));
  return l;
}

/* Makes room for need > cap elements, growing geometrically: the new place of the elements and the new capacity. */
typedef struct { T* data; i64 cap; } L_(Room_);
static inline CY_FN L_(Room_) L_(room_)(T* data, i64 len, i64 cap, i64 need, bool own, const CyLoc* loc) {
  i64 want = cap + (cap * (i64)sizeof(T) < (1 << 20) ? cap : cap / 2);
  i64 least = sizeof(T) <= 8 ? 40 / (i64)sizeof(T) : 4, most = CY_LIST_MAX_BYTES / (i64)sizeof(T);
  if (want < least) want = least;
  if (want > most) want = most;
  if (want < need) want = need;
  size_t bytes = L_(bytes_)(want, loc);
  char* buf;
  if (cap && !(((CyObj*)(void*)((char*)data - 8))->flags & CY_FIRST)) buf = (own ? cy_grow_own : cy_grow)((char*)data - 8, 8 + (size_t)len * sizeof(T), bytes);
  else {
    buf = cy_alloc(bytes, B_TID);
    if (len) memcpy(buf + 8, data, (size_t)len * sizeof(T));
  }
  return (L_(Room_)){ (T*)(void*)(buf + 8), (i64)((cy_usable_size(buf) - 8) / sizeof(T)) };
}
static CY_FN __attribute__((noinline)) void L_(grow_)(L* l, i64 need, const CyLoc* loc) {
  const L_(Room_) r = L_(room_)(l->data, CY_LEN(l), CY_CAP(l), need, false, loc);
  l->data = r.data;
  CY_SET_CAP(l, r.cap);
}
static inline CY_FN void L_(reserve)(L* l, i64 cap) { if (cap > CY_CAP(l)) L_(grow_)(l, cap, NULL); }

/* ------------------------------------------------------------------ single elements */

CY_INLINE void L_(push)(L* l, T v) {
  i64 n = CY_LEN(l);
  if (CY_UNLIKELY(n == CY_CAP(l))) L_(grow_)(l, n + 1, NULL);
  l->data[n] = v;
  CY_SET_LEN(l, n + 1);
}
/* The same in a loop that keeps address, length and room of the list in variables: nothing else in the loop changes them. The length in the
   list is always up to date, so everybody may read it and an exception finds the list as it is. */
static CY_FN __attribute__((noinline)) L_(Room_) L_(one_more_)(L* l) { /* it reads the length from the list: the loop has to keep less in registers */
  L_(grow_)(l, CY_LEN(l) + 1, NULL);
  return (L_(Room_)){ l->data, CY_CAP(l) };
}
CY_INLINE void L_(pushk)(L* l, T** d, i64* n, i64* cap, T v) {
  const i64 k = *n;
  if (CY_UNLIKELY(k == *cap)) {
    const L_(Room_) r = L_(one_more_)(l);
    *d = r.data;
    *cap = r.cap;
  }
  (*d)[k] = v;
  *n = k + 1;
  CY_SET_LEN(l, k + 1);
}
CY_INLINE T L_(pop)(L* l, const CyLoc* loc) {
  i64 n = CY_LEN(l) - 1;
  if (CY_UNLIKELY(n < 0)) cy_raise(CY_E_INDEX, loc, "pop from empty list");
  if (n >= CY_CAP(l)) __builtin_unreachable(); /* so gcc knows that the next push finds room */
  T v = l->data[n];
  CY_APART(v, &l->data[n]);
  if (L_HASPTR) l->data[n] = (T){0};
  CY_SET_LEN(l, n);
  return v;
}
static CY_FN void L_(del_at)(L* l, i64 i, const CyLoc* loc) {
  i64 n = CY_LEN(l);
  i = cy_index_set(i, n, loc);
  L_(move_)(l->data + i, l->data + i + 1, n - 1 - i);
  L_(shrink_)(l, n - 1, n);
}
static CY_FN T L_(pop_at)(L* l, i64 i, const CyLoc* loc) {
  if (CY_UNLIKELY(CY_LEN(l) == 0)) cy_raise(CY_E_INDEX, loc, "pop from empty list");
  T v = l->data[cy_index_pop(i, CY_LEN(l), loc)];
  L_(del_at)(l, i, loc);
  return v;
}
static CY_FN void L_(insert)(L* l, i64 i, T v) {
  i64 n = CY_LEN(l);
  if (i < 0) { i += n; if (i < 0) i = 0; }
  if (i > n) i = n;
  if (n == CY_CAP(l)) L_(grow_)(l, n + 1, NULL);
  L_(move_)(l->data + i + 1, l->data + i, n - i);
  l->data[i] = v;
  CY_SET_LEN(l, n + 1);
}

/* l.insert(to, l.pop(from)): only what lies between the two places moves. Address and length come as values, so that gcc can keep the header
   of a list in registers that nobody else knows. */
static CY_FN void L_(carry_)(T* d, i64 n, i64 to, i64 from, const CyLoc* loc) {
  if (CY_UNLIKELY(n == 0)) cy_raise(CY_E_INDEX, loc, "pop from empty list");
  from = cy_index(from, n, loc);
  n--; /* `to` is a place in the list without the element */
  if (to < 0) { to += n; if (to < 0) to = 0; }
  if (to > n) to = n;
  const T v = d[from];
  if (to > from) cy_shift(d + from, d + from + 1, (size_t)(to - from) * sizeof(T));
  else if (to < from) cy_shift(d + to + 1, d + to, (size_t)(from - to) * sizeof(T));
  d[to] = v;
}
CY_INLINE void L_(carry)(L* l, i64 to, i64 from, const CyLoc* loc) { L_(carry_)(l->data, CY_LEN(l), to, from, loc); }

/* ------------------------------------------------------------------ whole lists */

/* src may point into l: growing leaves the old buffer intact. */
static CY_FN void L_(append_raw)(L* l, T const* src, i64 n) {
  if (n <= 0) return;
  i64 len = CY_LEN(l);
  if (n > CY_CAP(l) - len) L_(grow_)(l, len + n, NULL);
  memcpy(l->data + len, src, (size_t)n * sizeof(T));
  CY_SET_LEN(l, len + n);
}
static inline CY_FN void L_(extend)(L* l, L* other) { L_(append_raw)(l, other->data, CY_LEN(other)); }

static CY_FN L* L_(copy)(L* l) {
  i64 n = CY_LEN(l);
  L* r = L_(new)(n);
  L_(copy_)(r->data, l->data, n);
  CY_SET_LEN(r, n);
  return r;
}
static CY_FN L* L_(concat)(L* a, L* b) {
  i64 n = CY_LEN(a), m = CY_LEN(b);
  L* r = L_(whole_)(n + m);
  L_(copy_)(r->data, a->data, n);
  if (m) L_(copy_)(r->data + n, b->data, m);
  return r;
}
/* a + b[lo:hi]; `has` as in cy_slice */
static CY_FN L* L_(concat_part)(L* a, L* b, i64 lo, i64 hi, int has) {
  i64 s;
  const i64 n = CY_LEN(a), m = cy_slice1(CY_LEN(b), lo, hi, has, &s);
  L* r = L_(whole_)(n + m);
  L_(copy_)(r->data, a->data, n);
  if (m == 1) r->data[n] = b->data[s];
  else if (m) L_(copy_)(r->data + n, b->data + s, m);
  return r;
}
/* Repeats the first `have` elements until there are n. Blocks stay cache-sized. */
static CY_FN void L_(spread_)(T* d, i64 have, i64 n) {
  const i64 block = have > (i64)(16384 / sizeof(T)) ? have : (i64)(16384 / sizeof(T)) / have * have;
  for (i64 k = have; k < n;) {
    i64 m = k < block ? k : block;
    if (m > n - k) m = n - k;
    memcpy(d + k, d, (size_t)m * sizeof(T));
    k += m;
  }
}
static CY_FN L* L_(repeat)(L* l, i64 n, const CyLoc* loc) {
  i64 len = CY_LEN(l), total;
  if (n <= 0 || len == 0) return L_(new)(0);
  if (__builtin_mul_overflow(len, n, &total)) total = INT64_MAX;
  L* r = L_(make_)(total, loc);
  L_(copy_)(r->data, l->data, len);
  L_(spread_)(r->data, len, total);
  CY_SET_LEN(r, total);
  return r;
}
/* Sets n elements of new memory, which is zero. */
static CY_FN void L_(fill)(T* d, T v, i64 n) {
  static T const zero;
  if (n == 0 || memcmp(&v, &zero, sizeof(T)) == 0) return;
  if (sizeof(T) == 1) { memset(d, *(const u8*)&v, (size_t)n); return; }
  i64 head = n < 32 ? n : 32;
  for (i64 i = 0; i < head; i++) d[i] = v;
  L_(spread_)(d, head, n);
}
/* n elements that the caller writes before anybody reads them: only for numbers, and only for the library (`__unset_list`) */
static CY_FN L* L_(unset)(i64 n, const CyLoc* loc) {
  if (n < 0) n = 0;
  size_t bytes = L_(bytes_)(n, loc);
  if (bytes < 1 << 16) { L* s = L_(make_)(n, loc); CY_SET_LEN(s, n); return s; }
  L* l = L_(make_)(0, loc);
  char* buf = cy_alloc_unset(bytes, B_TID);
  l->data = (T*)(void*)(buf + 8);
  CY_SET_CAP(l, n);
  CY_SET_LEN(l, n);
  return l;
}
static CY_FN L* L_(filled)(T v, i64 n, const CyLoc* loc) {
  if (n < 0) n = 0;
  L* l = L_(make_)(n, loc);
  CY_SET_LEN(l, n);
  L_(fill)(l->data, v, n);
  return l;
}
/* Header of a list that never changes its length, in front of its n elements: inside of an object, in static memory or on the stack */
static inline CY_FN void L_(embed)(L* l, T* data, i64 n) {
  l->h.tid = L_TID;
  l->data = data;
  CY_SET_LEN(l, n);
  CY_SET_CAP(l, n);
}
/* The list in a field of an object is about to be replaced, and nobody else ever knew it (cgen/sites/headers.rs). */
static inline CY_FN void L_(let_go)(const L* l) { if (CY_UNLIKELY(CY_CAP(l) > (i64)((32 << 10) / sizeof(T)))) cy_give_back((char*)l->data - 8); }
/* The same for a field or variable that has a reference to the list, see cy_replaced(). The old list is empty when its memory went. */
static inline CY_FN void L_(replaced)(L* old, const L* now, u64 since) {
  const i64 most = (i64)((32 << 10) / sizeof(T));
  const bool x = old && CY_CAP(old) > most, y = now && CY_CAP(now) > most;
  if (CY_UNLIKELY(x | y) && old != now && cy_replaced(x ? (char*)old->data - 8 : NULL, y ? (const char*)now->data - 8 : NULL, since)) {
    old->data = NULL;
    CY_SET_LEN(old, 0);
    CY_SET_CAP(old, 0);
  }
}
/* ------------------------------------------------------------------ lists that only one function knows (cgen/own.rs) */

/* Such a list is never passed when it grows: gcc could not keep a header in registers whose address a function gets. */
static CY_FN __attribute__((noinline)) L_(Room_) L_(more_)(T* data, i64 len, i64 cap, i64 need, const CyLoc* loc) { return L_(room_)(data, len, cap, need, CY_IS_SCALAR(T), loc); }
static inline CY_FN void L_(widen_)(L* l, i64 need, const CyLoc* loc) {
  const L_(Room_) r = L_(more_)(l->data, CY_LEN(l), CY_CAP(l), need, loc);
  l->data = r.data;
  CY_SET_CAP(l, r.cap);
}
/* reserve, push and append_raw */
static inline CY_FN void L_(spare)(L* l, i64 cap) { if (cap > CY_CAP(l)) L_(widen_)(l, cap, NULL); }
CY_INLINE void L_(add)(L* l, T v) {
  const i64 n = CY_LEN(l);
  if (CY_UNLIKELY(n == CY_CAP(l))) L_(widen_)(l, n + 1, NULL);
  l->data[n] = v;
  CY_SET_LEN(l, n + 1);
}
static inline CY_FN void L_(add_raw)(L* l, T const* src, i64 n) {
  if (n <= 0) return;
  const i64 len = CY_LEN(l);
  if (n > CY_CAP(l) - len) {
    const uintptr_t at = (uintptr_t)src - (uintptr_t)l->data; /* it may be a part of the list itself, whose old memory is gone then */
    L_(widen_)(l, len + n, NULL);
    if (at < (uintptr_t)len * sizeof(T)) src = (T const*)((uintptr_t)l->data + at);
  }
  memcpy(l->data + len, src, (size_t)n * sizeof(T));
  CY_SET_LEN(l, len + n);
}
/* The list becomes empty and gets room for `need` elements. `first` is its memory on the stack, for `room` elements. Memory of the heap is kept
   for the next round of a loop, unless it is much more than needed. */
static inline CY_FN void L_(restart)(L* l, T* first, i64 room, i64 need, const CyLoc* loc) {
  const i64 cap = CY_CAP(l), old = CY_LEN(l);
  CY_SET_LEN(l, 0);
  if (cap > room && (need > cap || (need < cap / 4 && cap > (i64)(4096 / sizeof(T))))) {
    l->data = first;
    CY_SET_CAP(l, room);
  } else if (L_HASPTR && old) memset((void*)l->data, 0, (size_t)old * sizeof(T));
  if (need > CY_CAP(l)) L_(widen_)(l, need, loc);
}
/* It becomes the new list t, which nobody else knows: its memory changes the owner. */
static inline CY_FN void L_(take)(L* l, T* first, i64 room, const L* t) {
  if (!CY_CAP(t)) { L_(restart)(l, first, room, 0, NULL); return; }
  l->data = t->data;
  l->lenp = t->lenp;
  l->capp = t->capp;
}
/* It keeps l[lo:hi] of itself; `has` as in cy_slice. */
static inline CY_FN void L_(cut)(L* l, i64 lo, i64 hi, int has) {
  i64 s;
  const i64 old = CY_LEN(l), n = cy_slice1(old, lo, hi, has, &s);
  if (s && n) memmove((void*)l->data, (const void*)(l->data + s), (size_t)n * sizeof(T));
  L_(shrink_)(l, n, old);
}
/* n times v. The memory may hold anything. */
static inline CY_FN void L_(refill)(L* l, T* first, i64 room, T v, i64 n, const CyLoc* loc) {
  if (n < 0) n = 0;
  const bool fresh = n > CY_CAP(l); /* new memory is zero */
  L_(restart)(l, first, room, n, loc);
  if (fresh) L_(fill)(l->data, v, n);
  else if (sizeof(T) == 1) memset((void*)l->data, *(const u8*)&v, (size_t)n);
  else for (i64 i = 0; i < n; i++) l->data[i] = v;
  CY_SET_LEN(l, n);
}
/* Keeps the memory visible to the collector as long as the function runs: gcc may otherwise only have an address in front of it or behind it. */
CY_INLINE void L_(keep_)(L* l) { __asm__ volatile("" : : "g"(l->data)); }
/* The same for a list that only its function knows: the function ends, so nobody needs the elements any more. Numbers in large memory go back at once,
   and the next call gets the same place: a search that marks what it has seen would leave megabytes to the collector every time. */
CY_INLINE void L_(end_)(L* l) {
  L_(keep_)(l);
  if (!L_HASPTR && CY_UNLIKELY(CY_CAP(l) > (i64)((32 << 10) / sizeof(T)))) cy_give_back((char*)l->data - 8);
}

/* Forgets the memory of the heap. */
static inline CY_FN void L_(drop)(L* l, T* first, i64 room) {
  l->data = first;
  CY_SET_LEN(l, 0);
  CY_SET_CAP(l, room);
}

/* Keeps the capacity. */
static CY_FN void L_(clear)(L* l) { L_(shrink_)(l, 0, CY_LEN(l)); }
/* Turns the elements from x to y around. With two places instead of two numbers gcc needs half as many instructions. */
CY_INLINE void L_(turn_)(T* x, T* y) { for (; x < y; x++, y--) { T t = *x; *x = *y; *y = t; } }
static CY_FN void L_(reverse)(L* l) { if (CY_LEN(l) > 1) L_(turn_)(l->data, l->data + CY_LEN(l) - 1); }

/* ------------------------------------------------------------------ slices */

static CY_FN L* L_(slice)(L* l, i64 lo, i64 hi, i64 step, int has, const CyLoc* loc) {
  i64 s, n = step == 1 ? cy_slice1(CY_LEN(l), lo, hi, has, &s) : step == -1 ? cy_slice_back(CY_LEN(l), lo, hi, has, &s) : cy_slice(CY_LEN(l), lo, hi, step, has, &s, loc);
  L* r = L_(whole_)(n);
  if (step == 1) L_(copy_)(r->data, l->data + s, n);
  else for (i64 k = 0; k < n; k++) r->data[k] = l->data[s + k * step];
  return r;
}
static CY_FN void L_(set_slice)(L* l, i64 lo, i64 hi, i64 step, int has, L* src, const CyLoc* loc) {
  i64 len = CY_LEN(l), m = CY_LEN(src), s;
  if (step != 1) {
    i64 n = cy_slice(len, lo, hi, step, has, &s, loc);
    if (n != m) cy_raise(CY_E_VALUE, loc, "attempt to assign sequence of size %lld to extended slice of size %lld", (long long)m, (long long)n);
    if (src == l) src = L_(copy)(l);
    for (i64 k = 0; k < n; k++) l->data[s + k * step] = src->data[k];
    return;
  }
  i64 n = cy_slice1(len, lo, hi, has, &s), now = len - n + m;
  if (now > CY_CAP(l)) L_(grow_)(l, now, loc);
  if (n != m) L_(move_)(l->data + s + m, l->data + s + n, len - s - n);
  L_(move_)(l->data + s, src->data, m); /* when src is l, its m elements all lie before those just moved */
  L_(shrink_)(l, now, len);
}
static CY_FN void L_(del_slice)(L* l, i64 lo, i64 hi, i64 step, int has, const CyLoc* loc) {
  i64 len = CY_LEN(l), s, n = step == 1 ? cy_slice1(len, lo, hi, has, &s) : cy_slice(len, lo, hi, step, has, &s, loc);
  if (n == 0) return;
  if (step == 1) {
    L_(move_)(l->data + s, l->data + s + n, len - s - n);
  } else {
    if (n == 1) step = 1;
    else if (step < 0) { s += (n - 1) * step; step = -step; }
    T* w = l->data + s;
    for (i64 k = 0; k < n; k++) { /* keep what lies between two removed elements */
      i64 from = s + k * step + 1, to = k + 1 < n ? from + step - 1 : len;
      L_(move_)(w, l->data + from, to - from);
      w += to - from;
    }
  }
  L_(shrink_)(l, len - n, len);
}
/* l[lo:hi] = from[lo2:hi2:step], without a list for the part of `from` when the elements can go straight to their places */
static inline CY_FN void L_(set_part)(L* l, i64 lo, i64 hi, int has, L* from, i64 lo2, i64 hi2, i64 step, int has2, const CyLoc* loc) {
  i64 s, q;
  const i64 have = CY_LEN(from), m = step == 1 ? cy_slice1(have, lo2, hi2, has2, &q) : step == -1 ? cy_slice_back(have, lo2, hi2, has2, &q) : cy_slice(have, lo2, hi2, step, has2, &q, loc);
  const i64 len = CY_LEN(l), n = cy_slice1(len, lo, hi, has, &s), now = len - n + m;
  if (m == 0) { L_(del_slice)(l, s, s + n, 1, 3, loc); return; }
  if (l != from) {
    if (n != m) {
      if (now > CY_CAP(l)) L_(grow_)(l, now, loc);
      L_(move_)(l->data + s + m, l->data + s + n, len - s - n);
    }
    T* d = l->data + s;
    T const* p = from->data + q;
    if (step == 1) L_(copy_)(d, p, m);
    else for (i64 k = 0; k < m; k++) d[k] = p[k * step];
    L_(shrink_)(l, now, len);
  } else if (n == m && step == -1 && q - m + 1 == s) { /* a part turned around where it is */
    L_(turn_)(l->data + s, l->data + q);
  } else if (n == m && step == 1) {
    L_(move_)(l->data + s, l->data + q, m);
  } else {
    L_(set_slice)(l, s, s + n, 1, 3, L_(slice)(from, lo2, hi2, step, has2, loc), loc);
  }
}

/* l[a:b + 1] = l[b:a - 1:-1] and l[:b + 1] = l[b::-1]: a part of the list is turned around. That is tested first, because working out two
   slices takes longer than turning a few elements. Everything else happens with a copy of the header, for the same reason as in carry. */
static CY_FN __attribute__((noinline)) L L_(turn_other_)(L l, i64 lo, i64 hi, int has, i64 lo2, i64 hi2, int has2, const CyLoc* loc) {
  L_(set_part)(&l, lo, hi, has, &l, lo2, hi2, -1, has2, loc);
  return l;
}
CY_INLINE void L_(turn_part)(L* l, i64 lo, i64 hi, int has, i64 lo2, i64 hi2, int has2, const CyLoc* loc) {
  const i64 len = CY_LEN(l), a = has & 1 ? lo : 0, b = has2 & 1 ? lo2 : len - 1;
  if (a >= 0 && a <= b && b < len && (has & 2 ? hi == b + 1 : b == len - 1) && (has2 & 2 ? hi2 >= 0 && hi2 == a - 1 : a == 0)) {
    L_(turn_)(l->data + a, l->data + b);
  } else *l = L_(turn_other_)(*l, lo, hi, has, lo2, hi2, has2, loc);
}

/* ------------------------------------------------------------------ comparisons */

#ifdef L_EQ
/* start may be negative like in Python's list.index */
static CY_FN i64 L_(find)(L* l, T v, i64 start) {
  if (start < 0) { start += CY_LEN(l); if (start < 0) start = 0; }
  if (CY_IS_SCALAR(T) && CY_PLAIN_EQ(L_EQ(x, y))) return CY_SCAN(T)(l->data, start, CY_LEN(l), &v);
  for (i64 i = start; i < CY_LEN(l); i++) if (L_EQ(l->data[i], v)) return i;
  return -1;
}
static CY_FN i64 L_(count)(L* l, T v) {
  i64 c = 0;
  if (CY_IS_SCALAR(T) && CY_PLAIN_EQ(L_EQ(x, y))) { /* no user code: a loop that the compiler can vectorise */
    T const* d = l->data;
    for (i64 i = 0, n = CY_LEN(l); i < n; i++) c += L_EQ(d[i], v) ? 1 : 0;
    return c;
  }
  for (i64 i = 0; i < CY_LEN(l); i++) c += L_EQ(l->data[i], v) ? 1 : 0;
  return c;
}
static CY_FN void L_(remove)(L* l, T v, const CyLoc* loc) {
  i64 i = L_(find)(l, v, 0);
  if (i < 0) cy_raise(CY_E_VALUE, loc, "list.remove(x): x not in list");
  if (CY_IS_SCALAR(T) && sizeof(T) == 8 && i < CY_LEN(l) && CY_LEN(l) - i <= 256) { /* a few elements: faster than a call of memmove */
    typedef u64 V_ __attribute__((vector_size(32), aligned(8), may_alias));
    u64 *d = (u64*)(void*)l->data;
    const i64 n = CY_LEN(l);
    for (; i + 5 <= n; i += 4) { const V_ t = *(const V_*)(d + i + 1); *(V_*)(d + i) = t; }
    for (; i + 1 < n; i++) { u64 t; memcpy(&t, l->data + i + 1, 8); memcpy(l->data + i, &t, 8); }
    CY_SET_LEN(l, n - 1);
    return;
  }
  if (i < CY_LEN(l)) L_(del_at)(l, i, loc);
}
static CY_FN bool L_(eq)(L* a, L* b) {
  if (a == b) return true;
  if (CY_LEN(a) != CY_LEN(b)) return false;
  if (CY_IS_SCALAR(T) && !CY_IS_FLOAT(T) && CY_PLAIN_EQ(L_EQ(x, y))) return CY_LEN(a) == 0 || memcmp(a->data, b->data, (size_t)CY_LEN(a) * sizeof(T)) == 0;
  for (i64 i = 0; i < CY_LEN(a) && i < CY_LEN(b); i++) if (!L_EQ(a->data[i], b->data[i])) return false;
  return CY_LEN(a) == CY_LEN(b);
}
#endif

#ifdef L_LT
typedef T L_(item_); /* T may be a macro like `void*`, which does not work in every declaration */
#define SX L
#define SX_E CY_CAT(L, _item_)
#define SX_KEY(p) (p)
#define SX_LT(a, b) L_LT(a, b)
#define SX_PLAIN (CY_IS_SCALAR(T) && CY_PLAIN_LT(L_LT(x, y)))
#include "sortkey.h"
#ifdef K_WORDS
#define S_(name) L_(name)
#define K T
#define K_LT(a, b) L_LT(a, b)
#include "sortcode.h"
#undef S_
#undef K
#undef K_LT
#define L_CODES 1
#endif

/* Never part of its caller: that could be a function that calls itself, and every call of it would need the stack for `local`. */
__attribute__((noinline)) static CY_FN void L_(sort)(L* l, bool reverse) {
  i64 n = CY_LEN(l);
  if (n < 2) return;
  if (CY_IS_SCALAR(T) && CY_PLAIN_LT(L_LT(x, y))) { /* no user code: sort in place. Reversing before and after gives a stable descending order. */
    if (reverse) L_(reverse)(l);
    if (!L_(order_)(l->data, n, NULL)) cy_raise(CY_E_MEMORY, NULL, "out of memory while sorting");
    if (reverse) L_(reverse)(l);
    return;
  }
#ifdef L_CODES
  if (n >= 64 && L_(codes)(l->data, l->data, n, reverse)) return;
#endif
  T local[CY_SORT_LOCAL_N(T)];
  T* a = local;
  i64 total = n <= CY_SORT_MIN_RUN ? n : 2 * n;
  if (total > CY_SORT_LOCAL_N(T)) a = (T*)((char*)cy_alloc(L_(bytes_)(total, NULL), B_TID) + 8);
  if (reverse) for (i64 i = 0; i < n; i++) a[i] = l->data[n - 1 - i]; else L_(copy_)(a, l->data, n);
  L_(order_)(a, n, a + n);
  if (CY_LEN(l) != n) cy_raise(CY_E_VALUE, NULL, "list modified during sort");
  if (reverse) for (i64 i = 0; i < n; i++) l->data[i] = a[n - 1 - i]; else L_(copy_)(l->data, a, n);
}
#undef L_CODES
#endif

#undef L_
#undef L
#undef T
#undef L_TID
#undef B_TID
#undef L_HASPTR
#undef L_EQ
#undef L_LT
