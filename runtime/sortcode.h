/* Sorting by keys of several parts, and by texts: `rows.sort(key=lambda r: (r.name, -r.price))`.

   Comparing such keys costs a branch for every part, and there are n log n comparisons. But every part has a number, or two for a text, that sorts
   the same way. The bits of these numbers that are the same in all keys decide nothing. The others, the most important ones first, are pushed
   together into one word, whose lowest bits hold the place of the element. Sorting these words by their upper bytes settles nearly everything;
   only elements that agree in all bits which found room are compared as before.

   Parameters: S_ (prefix), T, K, K_LT as in sortkey.h; K_WORDS (numbers of a key), K_TEXTS (how many parts are texts), K_TEXT(k, f) (text number f),
   K_TEXT_AT(f) (its first number) and K_CODE(k, w, skip) (writes the numbers to w; skip[f]: bytes at the start of text f that all keys share).
   K_LT must not allocate, throw or run code of the user: the words live in memory that the collector does not know. */
#ifndef CY_SORTCODE_COMMON_
#define CY_SORTCODE_COMMON_
typedef struct { u8 word, shift, bits; } CyPiece;
/* Two numbers for a text without its first `skip` bytes: 15 bytes, then how many there are. 0xFF: more than 15, the numbers do not tell all. */
CY_INLINE void cy_text_code(CyS s, i64 skip, u64* w) {
  u64 x[2] = { s.a, s.b };
  if (CY_UNLIKELY(skip | ((i64)s.b >= 0))) {
    const i64 n = cy_s_size(s) - skip;
    const char* p = CY_S_DATA(s) + skip;
    if (n > 15) {
      memcpy(x, p, 16);
      x[1] |= (u64)0xFF << 56;
    } else {
      x[0] = x[1] = 0;
      memcpy(x, p, (size_t)n);
      x[1] |= CY_S_TAG(n);
    }
  }
  w[0] = __builtin_bswap64(x[0]);
  w[1] = __builtin_bswap64(x[1]);
}
#define CY_CODE_CUT 0x40 /* the bit of the second number that says 0xFF */
/* How many bytes a and b have in common at the start, at most `most` */
static CY_UNUSED i64 cy_text_common(CyS a, CyS b, i64 most) {
  const char *p = CY_S_DATA(a), *q = CY_S_DATA(b);
  const i64 n = cy_s_size(b) < most ? cy_s_size(b) : most;
  i64 i = 0;
  while (i < n && p[i] == q[i]) i++;
  return i;
}
/* Sorts a[0..n) by its upper `digits` bytes; returns a or tmp, wherever the result is. */
static CY_UNUSED u64* cy_radix_words(u64* a, u64* tmp, i64 n, int digits) {
  u32 hist[8][256];
  memset(hist, 0, (size_t)digits * sizeof hist[0]);
  for (i64 i = 0; i < n; i++) for (int d = 0; d < digits; d++) hist[d][a[i] >> (56 - 8 * d) & 255]++;
  for (int d = digits - 1; d >= 0; d--) {
    u32 *pos = hist[d], sum = 0, most = 0;
    for (int b = 0; b < 256; b++) { const u32 c = pos[b]; most = c > most ? c : most; pos[b] = sum; sum += c; }
    if (most == (u32)n) continue; /* they all have the same byte there */
    for (i64 i = 0; i < n; i++) tmp[pos[a[i] >> (56 - 8 * d) & 255]++] = a[i];
    u64* t = a; a = tmp; tmp = t;
  }
  return a;
}
#endif

/* Is x before y? They agree in the sorted bytes. */
static inline CY_FN bool S_(before_)(u64 x, u64 y, K const* keys, i64 last, int place, bool exact) {
  if (exact || (x ^ y) >> place) return x < y;
  const u64 mask = ((u64)1 << place) - 1;
  const i64 i = (i64)(x & mask), j = (i64)(y & mask);
  return last < 0 ? K_LT(keys[i], keys[j]) : K_LT(keys[last - i], keys[last - j]);
}
static CY_FN void S_(ties_)(u64* a, i64 n, u64* tmp, K const* keys, i64 last, int place, bool exact) {
  if (n <= 12) {
    for (i64 i = 1; i < n; i++) {
      const u64 v = a[i];
      i64 j = i;
      for (; j > 0 && S_(before_)(v, a[j - 1], keys, last, place, exact); j--) a[j] = a[j - 1];
      a[j] = v;
    }
    return;
  }
  const i64 m = n / 2;
  S_(ties_)(a, m, tmp, keys, last, place, exact);
  S_(ties_)(a + m, n - m, tmp, keys, last, place, exact);
  if (!S_(before_)(a[m], a[m - 1], keys, last, place, exact)) return;
  memcpy(tmp, a, (size_t)m * sizeof *a);
  i64 i = 0, j = m, k = 0;
  while (i < m && j < n) a[k++] = S_(before_)(a[j], tmp[i], keys, last, place, exact) ? a[j++] : tmp[i++];
  while (i < m) a[k++] = tmp[i++];
}

/* Reorders data, stable, by keys (which may be data itself). false: nothing was done, the comparisons are the better way. */
static CY_FN bool S_(codes)(T* data, K const* keys, i64 n, bool reverse) {
  if (n >= (i64)1 << 32) return false;
  /* What is in order stays as it is. What is nearly in order, or in the opposite one, takes the merge sort about n steps. */
  int down = 0, up = 0;
  for (i64 i = 1; i < n && (down <= 8 || up <= 8); i++) {
    if (K_LT(keys[i], keys[i - 1])) down++;
    else if (up <= 8 && K_LT(keys[i - 1], keys[i])) up++;
  }
  if ((reverse ? up : down) == 0) return true;
  if (down <= 8 || up <= 8) return false;

  u64 w[K_WORDS], first[K_WORDS], diff[K_WORDS], all[K_WORDS];
  i64 skip[K_TEXTS + 1] = { 0 };
  bool exact, again, cut[K_WORDS];
  do {
    K_CODE(keys[0], first, skip);
    for (int k = 0; k < K_WORDS; k++) { diff[k] = 0; all[k] = first[k]; }
    for (i64 i = 1; i < n; i++) {
      for (int f = 0; f < K_TEXTS; f++) if (i + 8 < n) { const CyS s = K_TEXT(keys[i + 8], f); if (!cy_s_short(s)) __builtin_prefetch(CY_S_PTR(s) + skip[f]); }
      K_CODE(keys[i], w, skip);
      for (int k = 0; k < K_WORDS; k++) { diff[k] |= w[k] ^ first[k]; all[k] |= w[k]; }
    }
    exact = true;
    again = false;
    for (int k = 0; k < K_WORDS; k++) cut[k] = false;
    for (int f = 0; f < K_TEXTS; f++) {
      const int k = K_TEXT_AT(f);
      if (!(all[k + 1] & CY_CODE_CUT)) continue;
      exact = false;
      cut[k + 1] = true;
      if (diff[k] || skip[f]) continue;
      /* long texts that start alike, such as the names of files: look at what follows */
      const CyS s = K_TEXT(keys[0], f);
      i64 common = cy_s_size(s);
      for (i64 i = 1; i < n && common; i++) common = cy_text_common(s, K_TEXT(keys[i], f), common);
      skip[f] = common;
      again |= common > 0;
    }
  } while (again);

  /* Which bits go into the word */
  CyPiece piece[64];
  int pieces = 0;
  const int place = 64 - __builtin_clzll((u64)n - 1);
  int room = 64 - place;
  for (int k = 0; k < K_WORDS; k++) {
    for (u64 d = diff[k]; d;) {
      if (!room) { exact = false; break; }
      const int high = 63 - __builtin_clzll(d);
      const u64 gap = ~d & (((u64)2 << high) - 1); /* the bits below that do not differ */
      int low = gap ? 64 - __builtin_clzll(gap) : 0;
      if (high - low + 1 > room) { low = high - room + 1; exact = false; }
      piece[pieces++] = (CyPiece){ (u8)k, (u8)low, (u8)(high - low + 1) };
      room -= high - low + 1;
      d &= ((u64)1 << low) - 1;
    }
    if (cut[k]) break; /* texts that differ behind their 15 bytes have the same numbers: what follows in the key must not decide */
  }
  const int used = 64 - place - room;
  if (used == 0) return exact;
  if (!exact && used < place - 3) return false;

  const size_t bytes = (size_t)n * 2 * sizeof(u64);
  u64* words = cy_scratch(bytes);
  /* the elements as they were: small ones find room in the half of the words that is free at the end */
  const bool fits = sizeof(T) <= sizeof(u64);
  T* old = fits ? NULL : cy_scratch((size_t)n * sizeof(T));
  if (!words || (!fits && !old)) {
    if (words) cy_scratch_end(words, bytes);
    if (old) cy_scratch_end(old, (size_t)n * sizeof(T));
    return false;
  }
  const i64 last = reverse ? n - 1 : -1; /* sorting from the end and writing from the end gives a stable descending order */
  for (i64 i = 0; i < n; i++) {
    const i64 from = reverse ? last - i : i;
    for (int f = 0; f < K_TEXTS; f++) { const i64 j = reverse ? from - 8 : from + 8; if (j >= 0 && j < n) { const CyS s = K_TEXT(keys[j], f); if (!cy_s_short(s)) __builtin_prefetch(CY_S_PTR(s) + skip[f]); } }
    K_CODE(keys[from], w, skip);
    u64 c = 0;
    for (int p = 0; p < pieces; p++) c = c << (piece[p].bits & 63) | (w[piece[p].word] >> piece[p].shift & (~(u64)0 >> (64 - piece[p].bits)));
    words[i] = c << room << place | (u64)i;
  }
  /* A few bits more than it takes to tell n elements apart */
  const int enough = (place + 8 + 7) / 8, digits = (used + 7) / 8 < enough ? (used + 7) / 8 : enough, low = 64 - 8 * digits;
  u64 *a = cy_radix_words(words, words + n, n, digits), *tmp = a == words ? words + n : words;
  if (!exact || low > place + room)
    for (i64 i = 0, j; i < n; i = j) {
      for (j = i + 1; j < n && !((a[j] ^ a[i]) >> low); j++) {}
      if (j - i > 1) S_(ties_)(a + i, j - i, tmp, keys, last, place, exact);
    }
  T* const own = old; /* to free it */
  if (fits) old = (T*)(void*)tmp;
  memcpy(old, data, (size_t)n * sizeof(T));
  const u64 mask = ((u64)1 << place) - 1;
  for (i64 i = 0; i < n; i++) {
    if (i + 16 < n) { const i64 p = (i64)(a[i + 16] & mask); __builtin_prefetch(old + (reverse ? last - p : p)); }
    const i64 p = (i64)(a[i] & mask);
    data[reverse ? last - i : i] = old[reverse ? last - p : p];
  }
  cy_scratch_end(words, bytes);
  if (own) cy_scratch_end(own, (size_t)n * sizeof(T));
  return true;
}
#undef K_WORDS
#undef K_TEXTS
#undef K_TEXT
#undef K_TEXT_AT
#undef K_CODE
