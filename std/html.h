/* html.escape, in one pass over the text: &, <, > and, with quote, " and ' by their names. That is what Python's chain of replace() gives. The text itself when
   there is nothing to name. Reads the text and keeps no reference to it (effects/regions.rs counts on that). */
#ifndef CYPRA_HTML_H
#define CYPRA_HTML_H
#include "cypra.h"
#ifdef __SSE2__
#include <emmintrin.h>
#endif

/* Which of the 16 bytes at p have to be named, a bit for each. They are copied to `to` as well. */
static inline __attribute__((always_inline)) u32 cyh_marks(char* to, const char* p, bool quote) {
#ifdef __SSE2__
  const __m128i v = _mm_loadu_si128((const __m128i*)(const void*)p);
  _mm_storeu_si128((__m128i*)(void*)to, v);
  /* & and ', < and > differ in one bit each: 0x26 0x27, 0x3C 0x3E */
  const __m128i angle = _mm_cmpeq_epi8(_mm_or_si128(v, _mm_set1_epi8(2)), _mm_set1_epi8(0x3E));
  const __m128i rest = quote ? _mm_or_si128(_mm_cmpeq_epi8(_mm_or_si128(v, _mm_set1_epi8(1)), _mm_set1_epi8(0x27)), _mm_cmpeq_epi8(v, _mm_set1_epi8('"')))
                             : _mm_cmpeq_epi8(v, _mm_set1_epi8('&'));
  return (u32)_mm_movemask_epi8(_mm_or_si128(angle, rest));
#else
  u32 m = 0;
  for (int i = 0; i < 16; i++) m |= (u32)(p[i] == '&' || p[i] == '<' || p[i] == '>' || (quote && (p[i] == '"' || p[i] == '\''))) << i;
  memcpy(to, p, 16);
  return m;
#endif
}
static inline void cyh_name(CySB* sb, char c) {
  switch (c) {
    case '&': cy_sb_put(sb, "&amp;\0\0\0", 5); break;
    case '<': cy_sb_put(sb, "&lt;\0\0\0\0", 4); break;
    case '>': cy_sb_put(sb, "&gt;\0\0\0\0", 4); break;
    case '"': cy_sb_put(sb, "&quot;\0\0", 6); break;
    default: cy_sb_put(sb, "&#x27;\0\0", 6);
  }
}
/* The last bytes of a text, less than 16, with whatever behind them */
static inline void cyh_rest(char few[16], CyS s, const char* p, i64 n, i64 i) {
  if (cy_s_short(s)) { memcpy(few, &s, 16); return; } /* then it is all of the text */
  memset(few, 0, 16);
  memcpy(few, p + i, (size_t)(n - i));
}
/* Writes the text with the names to the end of sb. */
static __attribute__((unused, noinline)) void cyh_escape_into(CySB* sb, CyS s, bool quote) {
  const char* p = CY_S_DATA(s); /* of a short text: inside of s */
  const i64 n = cy_s_size(s);
  i64 i = 0;
  if (sb->cap - sb->len < n + 32) cy_sb_reserve(sb, n + 32);
  while (n - i >= 16) {
    const u32 m = cyh_marks(sb->p + sb->len, p + i, quote);
    if (!m) { i += 16; sb->len += 16; continue; }
    const int k = __builtin_ctz(m);
    sb->len += k;
    cyh_name(sb, p[i + k]);
    i += k + 1;
    if (sb->cap - sb->len < n - i + 32) cy_sb_reserve(sb, n - i + 32);
  }
  if (i < n) {
    char few[16];
    cyh_rest(few, s, p, n, i);
    const int left = (int)(n - i);
    u32 m = cyh_marks(sb->p + sb->len, few, quote) & ((1u << left) - 1);
    if (!m) sb->len += left;
    else {
      int from = 0;
      do {
        const int k = __builtin_ctz(m);
        for (; from < k; from++) sb->p[sb->len++] = few[from]; /* there is room: every name makes sure of the next 32 bytes */
        cyh_name(sb, few[k]);
        if (sb->cap - sb->len < 32) cy_sb_reserve(sb, 32);
        from = k + 1;
        m &= m - 1;
      } while (m);
      for (; from < left; from++) sb->p[sb->len++] = few[from];
    }
  }
  __asm__("" : : "r"(s.a)); /* the collector has to see the text while its bytes are read */
}
static __attribute__((unused)) CyR cyh_escape(CyS s, bool quote) {
  const char* p = CY_S_DATA(s);
  const i64 n = cy_s_size(s);
  char few[16], to[16];
  i64 i = 0;
  while (n - i >= 16 && !cyh_marks(to, p + i, quote)) i += 16;
  if (n - i < 16) {
    if (i == n) return cy_r(s);
    cyh_rest(few, s, p, n, i);
    if (!(cyh_marks(to, few, quote) & ((1u << (n - i)) - 1))) return cy_r(s);
  }
  CySB sb;
  cy_sb_init(&sb);
  cyh_escape_into(&sb, s, quote);
  return cy_r(cy_sb_finish(&sb));
}
#endif
