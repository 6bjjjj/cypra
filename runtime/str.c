/* Texts: storage, search, Unicode properties, number parsing, the string builder and formatting.

   A text is a value of 16 bytes, see text.h. The bytes of a long one lie
   - in a CY_T_BYTES object of the exact size, or in a part of one: slices share them;
   - in static memory (literals);
   - at the start of a StrBuf, a CY_T_BYTES object with room at its end, which cy_str_append uses to extend the text in place. */
#ifdef _WIN32
#define _CRT_RAND_S
#endif
#define CY_SB_INLINE
#include "internal.h"
#include <stdlib.h>
#include <time.h>
#ifdef __linux__
#include <sys/random.h>
#endif
#if defined(__SSE2__) && !defined(CY_NO_SIMD)
#include <emmintrin.h>
#define USE_SSE2 1
#endif

typedef __uint128_t u128;

#define CONCAT_EXACT_MAX 128    /* longer concatenations get a buffer with room to grow */
#define SHARE_MOST 8            /* a slice shares the bytes unless the object that holds them is more than so many times as large */
#define COUNT_MOST (64 << 10)   /* the characters of longer slices of texts that are not ASCII are counted when somebody asks */
#define STR_MAX ((i64)1 << 46)

#ifdef CY_GC_STRESS /* for tests: a collection before every allocation of this file */
static inline void* stress_alloc(size_t size, u32 tid) { cy_gc_collect(); return cy_alloc(size, tid); }
#define cy_alloc stress_alloc
#endif

/* Keeps an object visible to the conservative stack scan up to this point. */
#define KEEP(p) __asm__ volatile("" : : "g"(p))
#define KEEP_TEXT(s) KEEP((s).a)
#define PTR(s) CY_S_PTR(s)

/* ------------------------------------------------------------------ bytes */

static inline u64 rd8(const void* p) { u64 v; memcpy(&v, p, 8); return v; }
static inline u32 rd4(const void* p) { u32 v; memcpy(&v, p, 4); return v; }
static inline void wr8(void* p, u64 v) { memcpy(p, &v, 8); }
static inline void wr4(void* p, u32 v) { memcpy(p, &v, 4); }

typedef i8 V __attribute__((vector_size(16)));
typedef u8 VU __attribute__((vector_size(16)));
typedef u64 V2 __attribute__((vector_size(16)));
static inline V vload(const char* p) { V v; memcpy(&v, p, 16); return v; }
static inline void vstore(char* p, V v) { memcpy(p, &v, 16); }
static inline bool vhigh(V v) { V2 w = (V2)v; return ((w[0] | w[1]) & 0x8080808080808080ull) != 0; }

/* p[0..n) as a little-endian number, 0 <= n <= 8. Reads nothing outside of it. */
static inline u64 rd_part(const char* p, i64 n) {
  if (n >= 8) return rd8(p);
  if (n >= 4) return rd4(p) | (u64)rd4(p + n - 4) << 8 * (n - 4); /* overlapping bytes land on themselves */
  if (n > 0) return (u64)(u8)p[0] | (u64)(u8)p[n >> 1] << 8 * (n >> 1) | (u64)(u8)p[n - 1] << 8 * (n - 1);
  return 0;
}

/* The top bit of each byte */
static inline u64 lanes(V v) {
#ifdef USE_SSE2
  return (u32)_mm_movemask_epi8((__m128i)v);
#else
  V2 w = (V2)v;
  return ((w[0] >> 7 & 0x0101010101010101ull) * 0x0102040810204080ull) >> 56 | ((w[1] >> 7 & 0x0101010101010101ull) * 0x0102040810204080ull) >> 56 << 8;
#endif
}

/* memcpy that does not leave the function for short lengths */
static inline void copy(char* d, const char* s, i64 n) {
  if (n > 32) memcpy(d, s, (size_t)n);
  else if (n >= 16) { V a = vload(s), b = vload(s + n - 16); vstore(d, a); vstore(d + n - 16, b); }
  else if (n >= 8) { u64 a = rd8(s), b = rd8(s + n - 8); wr8(d, a); wr8(d + n - 8, b); }
  else if (n >= 4) { u32 a = rd4(s), b = rd4(s + n - 4); wr4(d, a); wr4(d + n - 4, b); }
  else if (n > 0) { char a = s[0], b = s[n >> 1], c = s[n - 1]; d[0] = a; d[n >> 1] = b; d[n - 1] = c; }
}

/* The bytes after the last whole word of n >= 8 bytes, without a read past the end */
static inline u64 rd_rest(const char* p, i64 n) { return rd8(p + n - 8) >> 8 * (7 - (n & 7)) >> 8; }

/* The n > 15 bytes of a new text right behind the header of its object, where there is room up to the next multiple of 8: slots are that large.
   Texts of up to 31 bytes are written in whole words. Most of them are hashed or compared at once, and a processor that is to read what several
   stores have written waits until all of them have reached the cache; a key of a dict took 30 ns longer that way. */
static inline void fill(char* d, const char* s, i64 n) {
  if (n >= 32) { memcpy(d, s, (size_t)n); return; }
  wr8(d, rd8(s));
  wr8(d + 8, rd8(s + 8));
  if (n >= 24) wr8(d + 16, rd8(s + 16));
  if (n & 7) wr8(d + (n & 24), rd_rest(s, n));
}

static inline bool equal(const char* a, const char* b, i64 n) {
  if (n > 16) return memcmp(a, b, (size_t)n) == 0;
  if (n >= 8) return ((rd8(a) ^ rd8(b)) | (rd8(a + n - 8) ^ rd8(b + n - 8))) == 0;
  return rd_part(a, n) == rd_part(b, n);
}

/* Bit 0 of every byte that is a UTF-8 continuation byte, and their number */
static inline u64 cont_bits(u64 x) { return x >> 7 & ~(x >> 6) & 0x0101010101010101ull; }
static inline i64 conts(u64 x) { return (i64)(cont_bits(x) * 0x0101010101010101ull >> 56); }
/* Offset of the n-th of the marked bytes, counted from 0 */
static inline i64 nth_mark(u64 marks, i64 n) {
  while (n--) marks &= marks - 1;
  return __builtin_ctzll(marks) >> 3;
}

/* Number of bytes equal to c, or of UTF-8 continuation bytes when c < 0 */
static inline __attribute__((always_inline)) i64 count_if(const char* p, i64 n, int c) {
  i64 total = 0;
  while (n >= 16) {
    i64 k = n / 16 < 255 ? n / 16 : 255;
    VU acc = {0};
    n -= k * 16;
    for (; k; k--, p += 16) { V v = vload(p); acc -= c < 0 ? (VU)(v < (i8)-64) : (VU)(v == (i8)c); }
    V2 w = (V2)acc;
    for (int i = 0; i < 2; i++)
      total += (i64)((((w[i] & 0x00FF00FF00FF00FFull) + ((w[i] >> 8) & 0x00FF00FF00FF00FFull)) * 0x0001000100010001ull) >> 48);
  }
  if (c < 0) return total + (n > 8 ? conts(rd8(p)) + conts(rd_part(p + 8, n - 8)) : conts(rd_part(p, n)));
  for (; n > 0; n--, p++) total += *p == (char)c;
  return total;
}
static i64 count_chars(const char* p, i64 n) { return n - count_if(p, n, -1); }
static inline i64 ones(u64 x) {
  x -= x >> 1 & 0x5555555555555555ull;
  x = (x & 0x3333333333333333ull) + (x >> 2 & 0x3333333333333333ull);
  return (i64)(((x + (x >> 4)) & 0x0F0F0F0F0F0F0F0Full) * 0x0101010101010101ull >> 56);
}

/* ------------------------------------------------------------------ UTF-8 */

static inline bool is_lead(char c) { return (i8)c >= -64; }

/* Decodes the character at p (valid UTF-8) and stores its length. */
static inline u32 decode(const char* s, int* len) {
  const u8* p = (const u8*)s;
  u32 c = p[0];
  if (c < 0x80) { *len = 1; return c; }
  if (c < 0xE0) { *len = 2; return (c & 31) << 6 | (p[1] & 63); }
  if (c < 0xF0) { *len = 3; return (c & 15) << 12 | (u32)(p[1] & 63) << 6 | (p[2] & 63); }
  *len = 4;
  return (c & 7) << 18 | (u32)(p[1] & 63) << 12 | (u32)(p[2] & 63) << 6 | (p[3] & 63);
}

static inline int encode(u32 c, char* p) {
  if (c < 0x80) { p[0] = (char)c; return 1; }
  if (c < 0x800) { p[0] = (char)(0xC0 | c >> 6); p[1] = (char)(0x80 | (c & 63)); return 2; }
  if (c < 0x10000) {
    p[0] = (char)(0xE0 | c >> 12); p[1] = (char)(0x80 | (c >> 6 & 63)); p[2] = (char)(0x80 | (c & 63));
    return 3;
  }
  p[0] = (char)(0xF0 | c >> 18); p[1] = (char)(0x80 | (c >> 12 & 63)); p[2] = (char)(0x80 | (c >> 6 & 63)); p[3] = (char)(0x80 | (c & 63));
  return 4;
}

/* Length of the valid sequence at p, or minus the length of the maximal invalid prefix (what one U+FFFD replaces). */
static int check_seq(const u8* p, i64 n) {
  u32 c = p[0];
  if (c < 0x80) return 1;
  int need = c >= 0xC2 && c <= 0xDF ? 2 : (c & 0xF0) == 0xE0 ? 3 : c >= 0xF0 && c <= 0xF4 ? 4 : 0;
  u8 lo = c == 0xE0 ? 0xA0 : c == 0xF0 ? 0x90 : 0x80, hi = c == 0xED ? 0x9F : c == 0xF4 ? 0x8F : 0xBF;
  if (!need) return -1;
  for (int i = 1; i < need; i++, lo = 0x80, hi = 0xBF)
    if (i >= n || p[i] < lo || p[i] > hi) return -i;
  return need;
}

/* Offset of the first invalid sequence, n if there is none; *conts: continuation bytes before it */
static i64 valid_prefix(const char* p, i64 n, i64* conts) {
  i64 i = 0, more = 0;
  while (i < n) {
    if (n - i >= 16 && !vhigh(vload(p + i))) { i += 16; continue; }
    if (n - i < 16 && n >= 16 && !vhigh(vload(p + n - 16))) break; /* what is left is ASCII: seen together with bytes in front of it */
    int k = check_seq((const u8*)p + i, n - i);
    if (k < 0) { n = i; break; }
    more += k - 1;
    i += k;
  }
  *conts = more;
  return n;
}

static inline bool ascii_space(u32 c) { return c <= 32 && (0x1F0003E00ull >> c & 1); }

/* Length of the white space character (as in str.isspace) that starts at s, 0 if it is something else */
static inline int space_len(const char* s) {
  const u8* p = (const u8*)s;
  if (p[0] < 0x80) return ascii_space(p[0]);
  if (p[0] == 0xC2) return p[1] == 0x85 || p[1] == 0xA0 ? 2 : 0;
  if (p[0] < 0xE1 || p[0] > 0xE3) return 0;
  u32 c = (u32)p[0] << 16 | (u32)p[1] << 8 | p[2];
  return c == 0xE19A80 || (c >= 0xE28080 && c <= 0xE2808A) || c == 0xE280A8 || c == 0xE280A9 || c == 0xE280AF || c == 0xE2819F ||
         c == 0xE38080 ? 3 : 0;
}

/* ------------------------------------------------------------------ creating texts */

/* The bytes of a text; those of a short one are inside of the variable that was opened. */
typedef struct Txt { const char* p; i64 n; } Txt;
#define OPEN(s) ((Txt){ CY_S_DATA(s), cy_s_size(s) })
#define LOW56 (~0ull >> 8)

const _Alignas(64) u64 cy_text_mask[4] = { ~0ull, ~0ull, 0, 0 };
static inline u64 mask_a(i64 n) { return rd8((const char*)cy_text_mask + 16 - n); }
static inline u64 mask_b(i64 n) { return rd8((const char*)cy_text_mask + 24 - n); }

/* The first n of 16 bytes as a text, 0 <= n <= 15 */
static inline CyS cut(u64 a, u64 b, i64 n) { return CY_SS(a & mask_a(n), (b & mask_b(n)) | CY_S_TAG(n)); }
/* The n bytes at p, 0 <= n <= 15. Reads nothing outside of them. */
static inline CyS short_at(const char* p, i64 n) {
  if (n >= 8) return CY_SS(rd8(p), rd8(p + n - 8) >> 8 * (15 - n) >> 8 | CY_S_TAG(n));
  return CY_SS(rd_part(p, n), CY_S_TAG(n));
}
/* Second word of a long text; conts < 0: not counted */
static inline u64 long_word(i64 n, i64 conts) { return (u64)n | ((u64)conts < CY_S_MANY ? (u64)conts : CY_S_MANY) << 36; }
/* The text of n > 15 bytes from bytes_new() */
static inline CyS whole(const char* d, i64 n, i64 conts) { return CY_SL(d, long_word(n, conts) | CY_S_WHOLE); }

static CY_COLD CY_NORET void too_long(const CyLoc* loc) { cy_raise(CY_E_MEMORY, loc, "string is too long"); }

/* Memory for the bytes of a text of exactly n > 15 bytes */
static inline char* bytes_new(i64 n) {
  if (CY_UNLIKELY(n > STR_MAX)) too_long(NULL);
  return (char*)cy_alloc(sizeof(CyObj) + (size_t)n, CY_T_BYTES) + sizeof(CyObj);
}
static i64 count_conts(const char* p, i64 n) {
  i64 total = 0;
  while (n >= 64) {
    if (!vhigh(vload(p) | vload(p + 16) | vload(p + 32) | vload(p + 48))) { p += 64; n -= 64; continue; }
    const i64 k = n < 1024 ? n : 1024; /* some more are likely to be near */
    total += count_if(p, k, -1);
    p += k; n -= k;
  }
  return total + count_if(p, n, -1);
}

/* fill() for at most 512 bytes, which tells whether there is one behind ASCII */
static inline bool fill_high(char* d, const char* s, i64 n) {
  if (n < 32) {
    u64 a = rd8(s), b = rd8(s + 8), high = a | b;
    wr8(d, a); wr8(d + 8, b);
    if (n >= 24) { a = rd8(s + 16); high |= a; wr8(d + 16, a); }
    if (n & 7) { b = rd_rest(s, n); high |= b; wr8(d + (n & 24), b); }
    return high & CY_S_HIGH;
  }
  V high = vload(s + n - 16);
  vstore(d + n - 16, high);
  for (i64 i = 0; i < n - 16; i += 16) { const V x = vload(s + i); high |= x; vstore(d + i, x); }
  return vhigh(high);
}
/* fill() that returns the number of continuation bytes. Most texts are ASCII, which shows while they are copied. */
static inline i64 fill_count(char* d, const char* s, i64 n) {
  if (n <= 512) return fill_high(d, s, n) ? count_conts(d, n) : 0;
  memcpy(d, s, (size_t)n);
  return count_conts(d, n);
}

/* A copy of n bytes; conts of them are continuation bytes, < 0: not counted yet */
static CyS text_of(const char* p, i64 n, i64 conts) {
  if (n <= 15) return n > 0 ? short_at(p, n) : CY_S_EMPTY;
  char* d = bytes_new(n);
  if (conts < 0) conts = fill_count(d, p, n); else fill(d, p, n);
  return whole(d, n, conts);
}

typedef struct StrBuf {
  CyObj h;
  i64 used;     /* bytes of data that belong to some text */
  i64 cap;
  u64 known;    /* hash and length of the text here that was hashed last, 32 bits each */
  char data[];
} StrBuf;
_Static_assert(offsetof(StrBuf, data) - offsetof(StrBuf, used) == CY_S_USED && offsetof(StrBuf, cap) == offsetof(StrBuf, used) + 8, "bg_str_append in gen.h knows these places");
static inline StrBuf* buf_of(const char* data) { return (StrBuf*)(data - offsetof(StrBuf, data)); }

/* Buffer for at least *cap bytes; *cap becomes the real capacity. */
static StrBuf* buf_new(i64* cap) {
  if (*cap > STR_MAX) too_long(NULL);
  size_t bytes = sizeof(StrBuf) + (size_t)*cap;
  StrBuf* b = cy_alloc(bytes, CY_T_BYTES);
  bytes = bytes <= CY_SMALL_MAX ? cy_class_size(cy_size_class(bytes)) : cy_usable_size(b);
  *cap = b->cap = (i64)(bytes - sizeof(StrBuf));
  return b;
}

/* Continuation bytes of a text, CY_S_MANY if they were not counted */
static inline i64 conts_of(CyS s) {
  if (!cy_s_short(s)) return (i64)CY_S_CONT(s.b);
  return CY_LIKELY(cy_s_ascii(s)) ? 0 : conts(s.a) + conts(s.b & LOW56);
}
static inline i64 conts_sum(i64 x, i64 y) { return x == (i64)CY_S_MANY || y == (i64)CY_S_MANY ? -1 : x + y; }

/* n bytes of a short text from offset off on */
static inline CyS sub_short(CyS s, i64 off, i64 n) {
  const u128 w = ((u128)(s.b & LOW56) << 64 | s.a) >> 8 * off;
  return cut((u64)w, (u64)(w >> 64), n);
}
/* The same for the len >= 16 bytes at p, 0 < n <= 15 */
static inline CyS sub_window(const char* p, i64 len, i64 off, i64 n) {
  const i64 over = off + 16 - len; /* so many bytes of a word pair would lie behind the end */
  if (CY_LIKELY(over <= 0)) return cut(rd8(p + off), rd8(p + off + 8), n);
  const u128 w = ((u128)rd8(p + len - 8) << 64 | rd8(p + len - 16)) >> 8 * over;
  return cut((u64)w, (u64)(w >> 64), n);
}
/* The same for more than 15 bytes, but not all of the text */
static __attribute__((noinline)) CyS sub_long(CyS s, i64 off, i64 n, i64 conts) {
  const i64 len = (i64)(s.b & CY_S_SIZE), all = (i64)CY_S_CONT(s.b);
  const char* p = PTR(s) + off;
  if (!all) conts = 0;
  else if (conts < 0) { /* count the shorter of the slice and the rest */
    if (n > len / 2 && all != (i64)CY_S_MANY && len - n <= COUNT_MOST) conts = all - count_conts(PTR(s), off) - count_conts(p + n, len - off - n);
    else if (n <= COUNT_MOST) conts = count_conts(p, n);
  }
  if (n * SHARE_MOST >= len && cy_slot_size(p) <= (size_t)n * SHARE_MOST) return CY_SL(p, long_word(n, conts));
  char* d = bytes_new(n);
  fill(d, p, n);
  KEEP_TEXT(s);
  return whole(d, n, conts);
}
/* The bytes [off, off + n) of s as a text; conts of them are continuation bytes, -1: nobody knows. Short ones are copied, long ones share the
   bytes unless they are a small part of the object. */
static inline CyS str_sub(CyS s, i64 off, i64 n, i64 conts) {
  if (n <= 0) return CY_S_EMPTY;
  if (cy_s_short(s)) return sub_short(s, off, n);
  const i64 len = (i64)(s.b & CY_S_SIZE);
  if (CY_LIKELY(n <= 15)) return sub_window(PTR(s), len, off, n);
  return n == len ? s : sub_long(s, off, n, conts);
}

CY_TEXT_FN(cy_str_keep_view, CY_S(s)) { /* the same limit as in sub_long */
  const i64 n = (i64)(s.b & CY_S_SIZE);
  if (cy_slot_size(PTR(s)) <= (size_t)n * SHARE_MOST) return s;
  char* d = bytes_new(n);
  fill(d, PTR(s), n);
  KEEP_TEXT(s);
  return whole(d, n, (i64)CY_S_CONT(s.b));
}

static inline void sb_room(CySB* sb, i64 n) { if (CY_UNLIKELY(sb->cap - sb->len < n)) cy_sb_reserve(sb, n); }

CY_TEXT_FN(cy_str_new, CY_V(const char*, data), CY_V(i64, len)) { return text_of(data, len, -1); }
CY_TEXT_FN(cy_str_owned, CY_V(const char*, data), CY_V(i64, len), CY_V(i64, conts)) {
  if (len <= 15) return len > 0 ? short_at(data, len) : CY_S_EMPTY;
  return whole(data, len, conts);
}

CY_TEXT_FN(cy_str_new_lossy, CY_V(const char*, data), CY_V(i64, len)) {
  i64 conts, ok = valid_prefix(data, len, &conts);
  if (ok >= len) return text_of(data, len, conts);
  CySB sb;
  cy_sb_init(&sb);
  for (;;) {
    cy_sb_lit(&sb, data, ok);
    data += ok; len -= ok;
    if (len <= 0) return cy_sb_finish(&sb);
    cy_sb_lit(&sb, "\xEF\xBF\xBD", 3);
    i64 bad = -check_seq((const u8*)data, len);
    data += bad; len -= bad;
    ok = valid_prefix(data, len, &conts);
  }
}

CY_TEXT_FN(cy_str_z, CY_V(const char*, z)) { return z ? cy_str_new_lossy(z, (i64)strlen(z)) : CY_S_EMPTY; }

CY_FUNC_FN(const char*, cy_cstr, CY_S(s)) {
  const Txt t = OPEN(s);
  char* p = (char*)cy_alloc(sizeof(CyObj) + (size_t)t.n + 1, CY_T_BYTES) + sizeof(CyObj);
  memcpy(p, t.p, (size_t)t.n);
  KEEP_TEXT(s);
  return p;
}

/* ------------------------------------------------------------------ hash, comparison, length */

u64 cy_text_seed[2]; /* 0 = not chosen yet */

static CY_COLD u64 choose_seed(void) {
  u64 s = 0;
#ifdef _WIN32
  unsigned a = 0, b = 0;
  if (rand_s(&a) == 0 && rand_s(&b) == 0) s = (u64)a << 32 | b;
#elif defined(__linux__)
  if (getrandom(&s, sizeof s, GRND_NONBLOCK) != (ssize_t)sizeof s) s = 0;
#endif
  s = cy_mix(s ^ (u64)(uintptr_t)&s ^ (u64)clock() << 32 ^ (u64)time(NULL)) | 1;
  u64 none = 0;
  if (!__atomic_compare_exchange_n(&cy_text_seed[0], &none, s, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) s = none;
  __atomic_store_n(&cy_text_seed[1], cy_mix(s), __ATOMIC_RELAXED);
  return s;
}
static inline u64 get_seed(void) {
  u64 s = __atomic_load_n(&cy_text_seed[0], __ATOMIC_RELAXED);
  return CY_LIKELY(s) ? s : choose_seed();
}
void cy_text_seeds(void) { get_seed(); }

#define mum cy_mum
/* None of these can appear in valid UTF-8, so no input can cancel them and collapse the state to a value without the seed. */
#define K1 CY_HASH1
#define K2 CY_HASH2
#define K3 CY_HASH3

/* The hash of n >= 16 bytes */
static u64 hash_bytes(const char* p, i64 n, u64 h) {
  const u64 len = (u64)n;
  if (n > 64) {
    u64 h1 = h ^ K2, h2 = h ^ K3;
    for (; n >= 56; n -= 48, p += 48) {
      h = mum(rd8(p) ^ K1, rd8(p + 8) ^ h);
      h1 = mum(rd8(p + 16) ^ K2, rd8(p + 24) ^ h1);
      h2 = mum(rd8(p + 32) ^ K3, rd8(p + 40) ^ h2);
    }
    h ^= h1 ^ h2;
  }
  return cy_hash_rest(p, n, h, len);
}

CY_FUNC_FN(bool, cy_str_same, CY_S(a), CY_S(b)) {
  const i64 n = (i64)(a.b & CY_S_SIZE);
  if (n <= 32) {
    const V2 d = ((V2)vload(PTR(a)) ^ (V2)vload(PTR(b))) | ((V2)vload(PTR(a) + n - 16) ^ (V2)vload(PTR(b) + n - 16));
    return (d[0] | d[1]) == 0;
  }
  return a.a == b.a || memcmp(PTR(a), PTR(b), (size_t)n) == 0;
}

CY_FUNC_FN(int, cy_str_cmp, CY_S(a), CY_S(b)) {
  if ((i64)(a.b & b.b) < 0) { /* as numbers with the first byte on top; the lengths come last and decide only when all bytes are equal */
    u64 x = __builtin_bswap64(a.a), y = __builtin_bswap64(b.a);
    if (x == y) { x = __builtin_bswap64(a.b); y = __builtin_bswap64(b.b); }
    return (x > y) - (x < y);
  }
  const Txt s = OPEN(a), t = OPEN(b);
  int c = memcmp(s.p, t.p, (size_t)(s.n < t.n ? s.n : t.n));
  return c ? (c > 0) - (c < 0) : (s.n > t.n) - (s.n < t.n);
}

/* ------------------------------------------------------------------ characters by index */

/* Offset of the n-th character after offset b, itself the start of a character or the end */
static i64 skip_fwd(const char* d, i64 b, i64 n, i64 len) {
  for (; n >= 32; b += 32) /* at most 4 per byte, so the sums cannot overflow into the next one */
    n -= 32 - (i64)((cont_bits(rd8(d + b)) + cont_bits(rd8(d + b + 8)) + cont_bits(rd8(d + b + 16)) + cont_bits(rd8(d + b + 24))) * 0x0101010101010101ull >> 56);
  for (; len - b >= 8; b += 8) {
    u64 c = cont_bits(rd8(d + b));
    i64 k = 8 - (i64)(c * 0x0101010101010101ull >> 56);
    if (k > n) return b + nth_mark(c ^ 0x0101010101010101ull, n);
    n -= k;
  }
  for (; b < len; b++) if (is_lead(d[b]) && n-- == 0) return b;
  return b;
}
/* Offset of the n-th character before offset b */
static i64 skip_back(const char* d, i64 b, i64 n) {
  for (; n >= 32; b -= 32)
    n -= 32 - (i64)((cont_bits(rd8(d + b - 8)) + cont_bits(rd8(d + b - 16)) + cont_bits(rd8(d + b - 24)) + cont_bits(rd8(d + b - 32))) * 0x0101010101010101ull >> 56);
  for (; n > 0 && b >= 8; b -= 8) {
    u64 c = cont_bits(rd8(d + b - 8));
    i64 k = 8 - (i64)(c * 0x0101010101010101ull >> 56);
    if (k >= n) return b - 8 + nth_mark(c ^ 0x0101010101010101ull, k - n);
    n -= k;
  }
  while (n > 0) n -= is_lead(d[--b]);
  return b;
}

/* What this thread found out about the long texts it asked about last: the number of characters, where the last access by index was and, once a
   second access was far from the one before it, the offsets of evenly spaced characters. A text is known by its address and length. An address
   can belong to other bytes only after a collection or the end of a region (gc.c), which start a new epoch for all threads. */
#define MARKS 1024
typedef struct Fact {
  const char* p;
  i64 len;
  u64 epoch;          /* 0: nothing here */
  i64 chars;          /* -1: not counted */
  i64 at, b;          /* character `at` is at offset b */
  int shift, jumps;   /* mark k is character k << shift; 0 = no marks */
  union { u32 near[MARKS]; i64 far[MARKS / 2]; } mark; /* far: for texts of 4 GB and more */
} Fact;
typedef struct Facts { u32 last, next; Fact e[4]; } Facts;
#if defined(CY_MT) && defined(_WIN32) && defined(__x86_64__)
/* The same native access as for cy_th in cypra.h: gcc's emulation would cost more than the lookup itself. */
__attribute__((section(".tls$BS"), used)) Facts cy_facts_tls = { 0 };
static inline __attribute__((const)) Facts* facts(void) {
  char* p;
  __asm__("movl _tls_index(%%rip), %k0\n\tmovq %%gs:0x58, %%rax\n\tmovq (%%rax,%0,8), %0\n\tleaq cy_facts_tls@SECREL32(%0), %0"
          : "=&r"(p) : : "rax");
  return (Facts*)(void*)p;
}
#else
#ifdef CY_MT
static __thread Facts facts_tls;
#else
static Facts facts_tls;
#endif
static inline Facts* facts(void) { return &facts_tls; }
#endif

/* For a thread that was interrupted in the middle of changing it */
void cy_str_forget(void) { memset(facts(), 0, sizeof(Facts)); }

static Fact* fact_of(CyS s) {
  Facts* c = facts();
  const i64 len = (i64)(s.b & CY_S_SIZE);
  const u64 epoch = __atomic_load_n(&cy_text_epoch, __ATOMIC_ACQUIRE);
  for (u32 i = c->last, k = 0; k < 4; k++, i = (i + 1) & 3)
    if (c->e[i].p == PTR(s) && c->e[i].len == len && c->e[i].epoch == epoch) return &c->e[c->last = i];
  Fact* e = &c->e[c->last = c->next++ & 3];
  if (!__atomic_load_n(&cy_text_noted, __ATOMIC_RELAXED)) __atomic_store_n(&cy_text_noted, true, __ATOMIC_RELAXED);
  e->p = PTR(s); e->len = len; e->epoch = epoch; e->chars = -1; e->at = e->b = 0; e->shift = e->jumps = 0;
  return e;
}

/* The hash of a text of more than 15 bytes. It is computed once for an object that holds just this text: 32 bits have room in its header. */
static u32 hash_half(const char* p, i64 n) { return cy_hash_half(hash_bytes(p, n, cy_text_seed[0])); }
#define PEEK(p) __atomic_load_n(p, __ATOMIC_RELAXED) /* threads of a parallel loop may do this for one text at the same time */
#define POKE(p, v) __atomic_store_n(p, v, __ATOMIC_RELAXED)
CY_FUNC_FN(u64, cy_str_hash_long, CY_S(s)) {
  const i64 n = (i64)(s.b & CY_S_SIZE);
  const char* p = PTR(s);
  if (s.b & CY_S_WHOLE) {
    u32 *at = &((CyObj*)(void*)(uintptr_t)(p - sizeof(CyObj)))->flags, h = PEEK(at);
    if (CY_UNLIKELY(!h)) POKE(at, h = hash_half(p, n));
    return cy_hash_whole(h);
  }
  if (s.b & CY_S_ROOM && n <= UINT32_MAX) {
    u64 *at = &buf_of(p)->known, h = PEEK(at);
    if ((i64)(u32)h != n) POKE(at, h = (u64)hash_half(p, n) << 32 | (u64)n);
    return cy_hash_whole((u32)(h >> 32));
  }
  return n > 15 ? cy_hash_whole(hash_half(p, n)) : 1; /* 1: no text */
}

CY_FUNC_FN(i64, cy_str_len_slow, CY_S(s)) {
  if (cy_s_short(s)) return cy_s_size(s) - conts(s.a) - conts(s.b & LOW56);
  const i64 n = (i64)(s.b & CY_S_SIZE), c = (i64)CY_S_CONT(s.b);
  if (c != (i64)CY_S_MANY) return n - c;
  Fact* e = fact_of(s);
  if (e->chars < 0) e->chars = n - count_conts(PTR(s), n);
  return e->chars;
}

static CY_COLD void fact_marks(Fact* e, i64 n) {
  bool wide = e->len > UINT32_MAX;
  int shift = 6;
  while (n >> shift >= (wide ? MARKS / 2 : MARKS)) shift++;
  i64 b = 0;
  for (i64 k = 0;; k++) {
    if (wide) e->mark.far[k] = b; else e->mark.near[k] = (u32)b;
    if (k == n >> shift) break;
    b = skip_fwd(e->p, b, (i64)1 << shift, e->len);
  }
  e->shift = shift;
}

/* Byte offset of character i of a text of n characters, 0 <= i <= n */
static i64 offset_of(CyS s, i64 i, i64 n) {
  const Txt t = OPEN(s);
  if (n == t.n) return i;
  if (i <= 48) return skip_fwd(t.p, 0, i, t.n);
  if (n - i <= 48) return skip_back(t.p, t.n, n - i);
  Fact* e = fact_of(s);
  i64 dist = i - e->at;
  if (dist == 1) { e->at = i; return e->b = skip_fwd(t.p, e->b, 1, t.n); }
  if (dist > 256 || dist < -256) {
    if (!e->shift && e->jumps++) fact_marks(e, n);
    if (e->shift) {
      i64 k = (i + ((i64)1 << e->shift >> 1)) >> e->shift; /* the nearest mark */
      if (k > n >> e->shift) k--;
      e->at = k << e->shift;
      e->b = t.n > UINT32_MAX ? e->mark.far[k] : e->mark.near[k];
    } else if (i < -dist) e->at = e->b = 0;
    else if (n - i < dist) { e->at = n; e->b = t.n; }
    dist = i - e->at;
  }
  e->b = dist >= 0 ? skip_fwd(t.p, e->b, dist, t.n) : skip_back(t.p, e->b, -dist);
  e->at = i;
  return e->b;
}

/* The character that starts at p */
static inline CyS char_at(const char* p) {
  const u8 c = (u8)*p;
  const i64 k = c < 0x80 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
  return CY_SS(rd_part(p, k), CY_S_TAG(k));
}
CY_TEXT_FN(cy_str_char_slow, CY_S(s), CY_V(i64, i), CY_V(const CyLoc*, loc)) {
  const i64 n = cy_str_len(s);
  if (i < 0) i += n;
  if ((u64)i >= (u64)n) cy_fail_index_of(i, n, loc, "string index out of range");
  const CyS r = char_at(CY_S_DATA(s) + offset_of(s, i, n));
  KEEP_TEXT(s);
  return r;
}
CY_TEXT_FN(cy_str_from, CY_S(s), CY_V(i64, pos)) {
  const CyS r = char_at(CY_S_DATA(s) + pos);
  KEEP_TEXT(s);
  return r;
}

CY_FUNC_FN(i64, cy_ord_slow, CY_S(s), CY_V(const CyLoc*, loc)) {
  const Txt t = OPEN(s);
  int k = 0;
  const u32 c = t.n ? decode(t.p, &k) : 0;
  if (k == 0 || k != t.n)
    cy_raise(CY_E_TYPE, loc, "ord() expected a character, but string of length %lld found", (long long)cy_str_len(s));
  return c;
}

CY_TEXT_FN(cy_chr_slow, CY_V(i64, c), CY_V(const CyLoc*, loc)) {
  if (c < 0 || c > 0x10FFFF) cy_raise(CY_E_VALUE, loc, "chr() arg not in range(0x110000)");
  if (c >= 0xD800 && c <= 0xDFFF) cy_raise(CY_E_VALUE, loc, "chr() arg is a surrogate code point");
  char p[4];
  return short_at(p, encode((u32)c, p));
}

/* ------------------------------------------------------------------ concatenation and slices */

/* Reserves the bytes [from, to) of b if from is still the end of its contents. */
static inline bool claim(StrBuf* b, i64 from, i64 to) {
#ifdef CY_MT /* two iterations of a parallel for may extend the same outer text */
  return __atomic_compare_exchange_n(&b->used, &from, to, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
#else
  if (b->used != from) return false;
  b->used = to;
  return true;
#endif
}
/* Writes a text at d, where there is room for it up to `end`; returns the place behind it. */
static inline char* put_text(char* d, const char* end, CyS s) {
  if (cy_s_short(s)) {
    const i64 n = (i64)(s.b >> 56 & 15);
    if (CY_LIKELY(end - d >= 16)) { wr8(d, s.a); wr8(d + 8, s.b); } /* what lies behind it is written over */
    else copy(d, (const char*)&s, n);
    return d + n;
  }
  const i64 n = (i64)(s.b & CY_S_SIZE);
  copy(d, PTR(s), n);
  return d + n;
}

#define GROW_IN_PLACE (32 << 10)
/* a + b of more than 15 bytes. grow: the result will be extended again. */
static __attribute__((noinline)) CyS concat_long(CyS a, CyS b, bool grow) {
  const i64 n = cy_s_size(a), m = cy_s_size(b), len = n + m;
  if (!m) return a;
  if (!n) return b;
  const i64 conts = conts_sum(conts_of(a), conts_of(b));
  i64 cap = len + len / 8;
  if (a.b & CY_S_ROOM) { /* never set in a short text */
    StrBuf* buf = buf_of(PTR(a));
    if (len <= buf->cap && claim(buf, n, len)) {
      put_text(buf->data + n, buf->data + buf->cap, b);
      KEEP_TEXT(b);
      return CY_SS(a.a, long_word(len, conts) | CY_S_ROOM);
    }
    grow |= buf->used == n;
  }
  if (grow) cap = a.b & CY_S_ROOM && len < 1 << 20 ? len * 2 : len + len / 2 + 16; /* like a list */
  /* What gets longer than a short text for the first time may well stay as it is. */
  if (len < CONCAT_EXACT_MAX && (!grow || cy_s_short(a))) {
    char* d = bytes_new(len);
    put_text(put_text(d, d + len, a), d + len, b);
    KEEP_TEXT(a); KEEP_TEXT(b);
    return whole(d, len, conts);
  }
  StrBuf* buf;
  if (grow && a.b & CY_S_ROOM && cap >= GROW_IN_PLACE && cap <= STR_MAX && claim(buf_of(PTR(a)), n, len)) {
    /* the end is ours, so nobody else writes behind it; a large buffer mostly gets longer where it lies, and all the texts in it stay */
    StrBuf* const from = buf_of(PTR(a));
    buf = cy_grow_text(from, sizeof(StrBuf) + (size_t)n, sizeof(StrBuf) + (size_t)len, sizeof(StrBuf) + (size_t)cap, false);
    if (buf != from) { from->used = n; buf->used = len; buf->known = 0; }
    buf->cap = cap = (i64)(cy_usable_size(buf) - sizeof(StrBuf));
    put_text(buf->data + n, buf->data + cap, b);
  } else {
    buf = buf_new(&cap);
    buf->used = len;
    put_text(put_text(buf->data, buf->data + cap, a), buf->data + cap, b);
  }
  KEEP_TEXT(a); KEEP_TEXT(b);
  return CY_SL(buf->data, long_word(len, conts) | CY_S_ROOM);
}
/* Two texts of 15 bytes together are put together in registers. */
/* Two short texts of len <= 15 bytes together */
static inline CyS concat_short(CyS a, CyS b, i64 len) {
  const u128 y = ((u128)(b.b & LOW56) << 64 | b.a) << 8 * (a.b >> 56 & 15);
  return CY_SS(a.a | (u64)y, (a.b & LOW56) | (u64)(y >> 64) | CY_S_TAG(len));
}
static inline CyS concat(CyS a, CyS b, bool grow) {
  if ((i64)(a.b & b.b) < 0) {
    const i64 len = (i64)(a.b >> 56 & 15) + (i64)(b.b >> 56 & 15);
    if (len <= 15) return concat_short(a, b, len);
  }
  return concat_long(a, b, grow);
}
CY_TEXT_FN(cy_str_concat, CY_S(a), CY_S(b)) { return concat(a, b, false); }
CY_TEXT_FN(cy_str_append, CY_S(a), CY_S(b)) { return concat(a, b, true); }

/* k finished texts one after the other. A buffer on the stack that is filled piece by piece and then read in words costs more than all the rest:
   the processor waits until every piece has left its store buffer. So short results are put together in registers, and those of up to 64 bytes
   are written in whole words, because what reads them next (a hash, a comparison) would wait just as long. */
CY_TEXT_FN(cy_str_join_few, CY_V(const CyS*, v), CY_V(i64, k)) {
  u64 all = ~0ull;
  i64 n = 0, conts = 0;
  for (i64 i = 0; i < k; i++) { all &= v[i].b; n += cy_s_size(v[i]); }
  if ((i64)all < 0 && n <= 15) {
    CyS r = v[0];
    for (i64 i = 1; i < k; i++) r = concat_short(r, v[i], (i64)(r.b >> 56 & 15) + (i64)(v[i].b >> 56 & 15));
    return r;
  }
  char *const d = bytes_new(n), *p = d;
  if (n <= 64) {
    u64 word = 0;
    i64 have = 0; /* bytes in it, 0 to 7 */
    for (i64 i = 0; i < k; i++) {
      const bool brief = cy_s_short(v[i]);
      for (i64 left = cy_s_size(v[i]), at = 0; left > 0; left -= 8, at += 8) {
        const i64 m = left < 8 ? left : 8;
        const u64 x = brief ? (at ? v[i].b & LOW56 : v[i].a) : m == 8 ? rd8(PTR(v[i]) + at) : rd_part(PTR(v[i]) + at, m);
        word |= x << 8 * have;
        if (have + m >= 8) { wr8(p, word); p += 8; word = have ? x >> 8 * (8 - have) : 0; have += m - 8; } else have += m;
      }
    }
    if (have) wr8(p, word); /* slots are multiples of 8 bytes */
  } else
    for (i64 i = 0; i < k; i++) {
      const i64 m = cy_s_size(v[i]);
      if (!cy_s_short(v[i])) memcpy(p, PTR(v[i]), (size_t)m);
      else if (d + n - p >= 16) { wr8(p, v[i].a); wr8(p + 8, v[i].b); }
      else copy(p, CY_S_DATA(v[i]), m);
      p += m;
    }
  for (i64 i = 0; i < k && conts >= 0; i++) conts = conts_sum(conts, conts_of(v[i]));
  KEEP(v);
  return whole(d, n, conts < 0 ? count_conts(d, n) : conts);
}

/* The n bytes at p as a text that is only looked at */
static inline CyS view(const char* p, i64 n) { return n <= 15 ? text_of(p, n, -1) : CY_SL(p, long_word(n, count_conts(p, n))); }
CY_TEXT_FN(cy_str_add, CY_S(a), CY_V(CySB*, sb), CY_V(bool, grow)) {
  if (!sb->len) return a;
  if (!cy_s_truth(a)) return cy_sb_finish(sb); /* concat() would return the view, and its bytes may be on the stack */
  const CyS r = concat(a, view(sb->p, sb->len), grow);
  KEEP(sb->p);
  return r;
}

CY_TEXT_FN(cy_str_repeat, CY_S(s), CY_V(i64, n), CY_V(const CyLoc*, loc)) {
  const Txt t = OPEN(s);
  if (n <= 0 || !t.n) return CY_S_EMPTY;
  if (n == 1) return s;
  i64 len, conts;
  if (__builtin_mul_overflow(t.n, n, &len)) cy_raise(CY_E_OVERFLOW, loc, "repeated string is too long");
  if (len > STR_MAX) too_long(loc);
  char few[16], *d = len <= 15 ? few : bytes_new(len);
  if (t.n == 1) memset(d, *t.p, (size_t)len);
  else {
    copy(d, t.p, t.n);
    for (i64 done = t.n; done < len; done *= 2) memcpy(d + done, d, (size_t)(done < len - done ? done : len - done));
  }
  if (len <= 15) return short_at(few, len);
  conts = conts_of(s);
  KEEP_TEXT(s);
  return whole(d, len, conts == (i64)CY_S_MANY ? -1 : conts * n);
}

i64 cy_slice(i64 len, i64 lo, i64 hi, i64 step, int has, i64* start, const CyLoc* loc) {
  if (step == 0) cy_raise(CY_E_VALUE, loc, "slice step cannot be zero");
  if (step == INT64_MIN) step = -INT64_MAX;
  /* Valid bounds are 0..len going up and -1..len-1 going down. */
  i64 least = step < 0 ? -1 : 0, most = step < 0 ? len - 1 : len;
  if (!(has & 1)) lo = step < 0 ? most : least;
  else if (lo < 0) { lo += len; if (lo < least) lo = least; }
  else if (lo > most) lo = most;
  if (!(has & 2)) hi = step < 0 ? least : most;
  else if (hi < 0) { hi += len; if (hi < least) hi = least; }
  else if (hi > most) hi = most;
  *start = lo;
  if (step > 0) return lo < hi ? (hi - lo - 1) / step + 1 : 0;
  return hi < lo ? (lo - hi - 1) / -step + 1 : 0;
}

CY_TEXT_FN(cy_str_slice, CY_S(s), CY_V(i64, lo), CY_V(i64, hi), CY_V(i64, step), CY_V(int, has), CY_V(const CyLoc*, loc)) {
  if (CY_LIKELY(step == 1 && cy_s_ascii(s))) {
    const i64 len = cy_s_size(s);
    if (!(has & 1)) lo = 0;
    else if (lo < 0) { lo += len; if (lo < 0) lo = 0; }
    if (!(has & 2) || hi > len) hi = len;
    else if (hi < 0) { hi += len; if (hi < 0) hi = 0; }
    return str_sub(s, lo, hi - lo, 0); /* empty when lo is behind hi */
  }
  i64 i, chars = cy_str_len(s), n = cy_slice(chars, lo, hi, step, has, &i, loc);
  if (n == 0) return CY_S_EMPTY;
  const Txt t = OPEN(s);
  if (step == 1 || n == 1) {
    const i64 b = offset_of(s, i, chars), size = offset_of(s, i + n, chars) - b;
    return str_sub(s, b, size, size - n);
  }
  if (chars == t.n) {
    if (step == -1 && t.n <= 15 && n == t.n) { /* backwards: the bytes of both words turned around, down to the front */
      const u128 w = ((u128)__builtin_bswap64(s.a) << 64 | __builtin_bswap64(s.b & LOW56)) >> 8 * (16 - n);
      return CY_SS((u64)w, (u64)(w >> 64) | CY_S_TAG(n));
    }
    char few[24], *d = n <= 15 ? few : bytes_new(n), *to = d;
    const char* p = t.p + i;
    i64 left = n;
    if (step == -1) for (; left >= 8; left -= 8, to += 8, p -= 8) wr8(to, __builtin_bswap64(rd8(p - 7)));
    for (i64 k = 0; k < left; k++) to[k] = p[k * step];
    KEEP_TEXT(s);
    return n <= 15 ? short_at(few, n) : whole(d, n, 0);
  }
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_reserve(&sb, t.n < n * 4 ? t.n : n * 4);
  for (i64 b = offset_of(s, i, chars);;) {
    int k;
    decode(t.p + b, &k);
    cy_sb_lit(&sb, t.p + b, k);
    if (--n == 0) break;
    b = step > 0 ? skip_fwd(t.p, b, step, t.n) : skip_back(t.p, b, -step);
  }
  KEEP_TEXT(s);
  return cy_sb_finish(&sb);
}

/* ------------------------------------------------------------------ search */

/* BLK bytes are compared at once. bits() turns the result into a mask with 1 << LANE bits per byte. */
#ifdef USE_SSE2
#define BLK 16
#define LANE 0
typedef __m128i Pat, Hits;
static inline Pat pat(char c) { return _mm_set1_epi8(c); }
static inline Hits eq(const char* p, Pat c) { return _mm_cmpeq_epi8(_mm_loadu_si128((const __m128i*)(const void*)p), c); }
static inline u64 bits(Hits h) { return (u32)_mm_movemask_epi8(h); }
#else
#define BLK 8
#define LANE 3
typedef u64 Pat, Hits;
static inline Pat pat(char c) { return 0x0101010101010101ull * (u8)c; }
static inline Hits eq(const char* p, Pat c) {
  u64 x = rd8(p) ^ c, low = 0x7F7F7F7F7F7F7F7Full;
  return ~(((x & low) + low) | x | low);
}
static inline u64 bits(Hits h) { return h; }
#endif
#define FIRST(mask) (__builtin_ctzll(mask) >> LANE)
#define LAST(mask) ((63 - __builtin_clzll(mask)) >> LANE)

static inline const char* find_byte(const char* p, i64 n, char c) {
  Pat a = pat(c);
  const char* end = p + n;
  for (; end - p >= 4 * BLK; p += 4 * BLK)
    if (bits(eq(p, a) | eq(p + BLK, a) | eq(p + 2 * BLK, a) | eq(p + 3 * BLK, a))) break;
  for (; end - p >= BLK; p += BLK) { u64 m = bits(eq(p, a)); if (m) return p + FIRST(m); }
  if (n >= BLK) { u64 m = bits(eq(end - BLK, a)); return m ? end - BLK + FIRST(m) : NULL; }
  for (; p < end; p++) if (*p == c) return p;
  return NULL;
}

/* Length of the common prefix, or some value < n that is close to it */
static inline i64 common(const char* a, const char* b, i64 n) {
  i64 i = 0;
  for (; i + 8 <= n; i += 8) { u64 x = rd8(a + i) ^ rd8(b + i); if (x) return i + (__builtin_ctzll(x) >> 3); }
  while (i < n && a[i] == b[i]) i++;
  return i;
}

/* Rabin-Karp modulo 2^61 - 1 with a secret base: slower, but linear however repetitive the input is. dir -1 finds the last match. */
#define M61 ((1ull << 61) - 1)
static inline u64 mul61(u64 a, u64 b) {
  u128 t = (u128)a * b;
  u64 r = (u64)(t & M61) + (u64)(t >> 61);
  return r >= M61 ? r - M61 : r;
}
static CY_COLD const char* find_hashed(const char* h, i64 len, const char* n, i64 m, int dir) {
  if (m > len) return NULL;
  u64 base = get_seed() % (M61 - 1024) + 512, top = 1, want = 0, got = 0;
  const char *x = dir > 0 ? h : h + len - 1, *y = dir > 0 ? n : n + m - 1;
  for (i64 i = 0; i < m; i++) {
    top = mul61(top, base);
    want = mul61(want, base) + (u8)y[i * dir];
    got = mul61(got, base) + (u8)x[i * dir];
  }
  for (i64 i = m;; i++) {
    const char* at = dir > 0 ? x + i - m : x - i + 1;
    if (got % M61 == want % M61 && memcmp(at, n, (size_t)m) == 0) return at;
    if (i >= len) return NULL;
    got = mul61(got, base) + (u8)x[i * dir] + (M61 - mul61(top, (u8)x[(i - m) * dir]));
    if (got >= M61) got -= M61;
  }
}

/* Looks at the candidate places p + FIRST(mask). True if the search is over, with the result in *out. The work spent on false
   candidates is charged to a budget that grows with the distance covered; when it runs out, find_hashed takes over. */
static inline bool verify(const char* p, u64 mask, const char* end, const char* n, i64 m, i64* budget, const char** out) {
  for (; mask; mask &= mask - 1) {
    const char* q = p + FIRST(mask);
    i64 k = common(q, n, m);
    if (k == m) { *out = q; return true; }
    if (CY_UNLIKELY((*budget -= k >> 3) < 0)) { *out = find_hashed(q + 1, end - q - 1, n, m, 1); return true; }
  }
  return false;
}

/* First occurrence of n[0..m) in h[0..len), m >= 1. Tests the first and last byte of the needle at many places at once. */
static const char* find_mem(const char* h, i64 len, const char* n, i64 m) {
  if (m == 1) return find_byte(h, len, *n);
  if (m > len) return NULL;
  const char *p = h, *end = h + len, *last = end - m, *q = NULL;
  Pat a = pat(n[0]), z = pat(n[m - 1]);
  i64 budget = 512;
#define HITS(i) (eq(p + (i) * BLK, a) & eq(p + (i) * BLK + m - 1, z))
  for (; last - p >= 4 * BLK - 1; p += 4 * BLK) {
    Hits x[4] = { HITS(0), HITS(1), HITS(2), HITS(3) };
    if (!bits(x[0] | x[1] | x[2] | x[3])) continue;
    for (int i = 0; i < 4; i++) if (verify(p + i * BLK, bits(x[i]), end, n, m, &budget, &q)) return q;
    budget += 8;
  }
  for (; last - p >= BLK - 1; p += BLK) if (verify(p, bits(HITS(0)), end, n, m, &budget, &q)) return q;
  i64 done = BLK - (last - p + 1); /* fewer than BLK places are left: step back over `done` of them */
  if (last - h >= BLK - 1) {
    p -= done;
    if (done < BLK) verify(p, bits(HITS(0)) & (~0ull << (done << LANE)), end, n, m, &budget, &q);
    return q;
  }
  for (; p <= last; p++) if (*p == *n && common(p, n, m) == m) return p;
  return NULL;
}

static const char* rfind_mem(const char* h, i64 len, const char* n, i64 m) {
  if (m > len) return NULL;
  const char* p = h + len - m + 1; /* candidates are below p */
  Pat a = pat(n[0]), z = pat(n[m - 1]);
  for (i64 budget = 512; p - h >= BLK; budget += 2) {
    p -= BLK;
    for (u64 mask = bits(HITS(0)); mask;) {
      int i = LAST(mask);
      i64 k = common(p + i, n, m);
      if (k == m) return p + i;
      if (CY_UNLIKELY((budget -= k >> 3) < 0)) return find_hashed(h, p + i - h + m - 1, n, m, -1);
      mask &= i ? ~0ull >> (64 - (i << LANE)) : 0;
    }
  }
  while (p-- > h) if (*p == *n && common(p, n, m) == m) return p;
  return NULL;
}

/* Number of characters in the first n bytes from offset b */
static inline i64 chars_in(CyS s, i64 b, i64 n) { return cy_s_ascii(s) ? n : n - count_conts(CY_S_DATA(s) + b, n); }

/* Short texts are searched without memory. Bit k of the result: byte k is c */
static inline u32 at_short(CyS s, u64 c) { return (u32)lanes((V)((V)(V2){ s.a, s.b } == (i8)c)) & ((1u << (s.b >> 56 & 15)) - 1); }
/* Offset of the short text p of m > 0 bytes in the short text s, or -1 */
static inline i64 find_short(CyS s, CyS p, i64 m) {
  u32 at = at_short(s, p.a & 255);
  if (m == 1) return at ? __builtin_ctz(at) : -1;
  for (at &= at_short(s, p.a >> 8 & 255) >> 1; at; at &= at - 1) {
    const i64 i = __builtin_ctz(at);
    if (m == 2) return i;
    if (i + m > (i64)(s.b >> 56 & 15)) break;
    const CyS x = sub_short(s, i, m);
    if (((x.a ^ p.a) | (x.b ^ p.b)) == 0) return i;
  }
  return -1;
}
static __attribute__((noinline)) i64 find_from(CyS s, CyS sub, i64 start) {
  const Txt h = OPEN(s), t = OPEN(sub);
  i64 b = 0;
  if (start) {
    const i64 n = cy_str_len(s);
    if (start < 0 && (start += n) < 0) start = 0;
    if (start > n) return -1;
    b = offset_of(s, start, n);
  }
  if (!t.n) return start;
  const char* p = find_mem(h.p + b, h.n - b, t.p, t.n);
  return p ? start + chars_in(s, b, p - h.p - b) : -1;
}
static __attribute__((noinline)) bool contains(Txt h, Txt n) { return !n.n || find_mem(h.p, h.n, n.p, n.n) != NULL; }

CY_FUNC_FN(bool, cy_str_contains, CY_S(s), CY_S(sub)) {
  if ((i64)(s.b & sub.b) < 0) return sub.b == CY_S_TAG(0) || find_short(s, sub, (i64)(sub.b >> 56 & 15)) >= 0;
  return contains(OPEN(s), OPEN(sub));
}
CY_FUNC_FN(i64, cy_str_find, CY_S(s), CY_S(sub), CY_V(i64, start)) {
  if ((i64)(s.b & sub.b) < 0 && !start && sub.b != CY_S_TAG(0) && cy_s_ascii(s)) return find_short(s, sub, (i64)(sub.b >> 56 & 15));
  return find_from(s, sub, start);
}

CY_FUNC_FN(i64, cy_str_rfind, CY_S(s), CY_S(sub)) {
  const Txt h = OPEN(s), t = OPEN(sub);
  if (!t.n) return cy_str_len(s);
  const char* p = rfind_mem(h.p, h.n, t.p, t.n);
  return p ? chars_in(s, 0, p - h.p) : -1;
}

CY_FUNC_FN(i64, cy_str_index, CY_S(s), CY_S(sub), CY_V(const CyLoc*, loc)) {
  i64 i = cy_str_find(s, sub, 0);
  if (i < 0) cy_raise(CY_E_VALUE, loc, "substring not found");
  return i;
}

CY_FUNC_FN(i64, cy_str_count, CY_S(s), CY_S(sub)) {
  if (cy_s_short(s) && sub.b == CY_S_TAG(1)) return ones(at_short(s, sub.a));
  const Txt h = OPEN(s), t = OPEN(sub);
  if (!t.n) return cy_str_len(s) + 1;
  if (t.n == 1) return count_if(h.p, h.n, (u8)t.p[0]);
  i64 n = 0;
  const char *p = h.p, *end = p + h.n;
  for (; (p = find_mem(p, end - p, t.p, t.n)) != NULL; p += t.n) n++;
  return n;
}

CY_FUNC_FN(bool, cy_str_startswith, CY_S(s), CY_S(p)) {
  const i64 n = cy_s_size(p);
  if (n > cy_s_size(s)) return false;
  if (!cy_s_short(p)) return memcmp(PTR(s), PTR(p), (size_t)n) == 0;
  const bool far = !cy_s_short(s);
  const u64 a = far ? rd8(PTR(s)) : s.a, b = far ? rd8(PTR(s) + 8) : s.b;
  return (((a ^ p.a) & mask_a(n)) | ((b ^ p.b) & mask_b(n))) == 0;
}
CY_FUNC_FN(bool, cy_str_endswith, CY_S(s), CY_S(p)) {
  const i64 n = cy_s_size(p), len = cy_s_size(s);
  if (n > len) return false;
  if (!cy_s_short(p)) return memcmp(PTR(s) + len - n, PTR(p), (size_t)n) == 0;
  const CyS end = str_sub(s, len - n, n, -1);
  return ((end.a ^ p.a) | (end.b ^ p.b)) == 0;
}
CY_TEXT_FN(cy_str_removeprefix, CY_S(s), CY_S(p)) { return cy_str_startswith(s, p) ? str_sub(s, cy_s_size(p), cy_s_size(s) - cy_s_size(p), -1) : s; }
CY_TEXT_FN(cy_str_removesuffix, CY_S(s), CY_S(p)) { return cy_str_endswith(s, p) ? str_sub(s, 0, cy_s_size(s) - cy_s_size(p), -1) : s; }

/* ------------------------------------------------------------------ splitting, joining, replacing */

static CY_COLD void list_grow(CyListStr* l) {
  i64 n = CY_LEN(l);
  size_t bytes = sizeof(CyObj) + (size_t)(n ? n * 2 : 5) * sizeof(CyS);
  char* buf = n ? cy_grow((char*)l->data - sizeof(CyObj), sizeof(CyObj) + (size_t)n * sizeof(CyS), bytes) : cy_alloc(bytes, CY_T_BUF_STR);
  l->data = (CyS*)(void*)(buf + sizeof(CyObj));
  CY_SET_CAP(l, (cy_usable_size(buf) - sizeof(CyObj)) / sizeof(CyS));
}
static inline void list_push(CyListStr* l, CyS s) {
  i64 n = CY_LEN(l);
  if (CY_UNLIKELY(n == CY_CAP(l))) list_grow(l);
  l->data[n] = s;
  CY_SET_LEN(l, n + 1);
}

/* A new list of n > 0 texts, for now all None */
static CyListStr* texts_new(i64 n) {
  CyListStr* l = cy_alloc(sizeof(CyListStr), CY_T_LIST_STR);
  const size_t bytes = sizeof(CyObj) + (size_t)n * sizeof(CyS);
  char* buf = cy_alloc(bytes, CY_T_BUF_STR);
  l->data = (CyS*)(void*)(buf + sizeof(CyObj));
  CY_SET_CAP(l, ((bytes <= CY_SMALL_MAX ? cy_class_size(cy_size_class(bytes)) : cy_usable_size(buf)) - sizeof(CyObj)) / sizeof(CyS));
  CY_SET_LEN(l, n);
  return l;
}

/* Splitting on one byte c, or on ASCII white space (c < 0), works on masks of 64 bytes: words are too short for a search per word to pay off.
   The first round only counts, so that the list has its final size from the start. */
static inline __attribute__((always_inline)) u64 cuts16(V v, int c) {
  return lanes(c >= 0 ? (V)(v == (i8)c) : (V)(v == (i8)' ') | ((V)(v > (i8)8) & (V)(v < (i8)14)) | ((V)(v > (i8)27) & (V)(v < (i8)32)));
}
/* For the bytes from offset `at` on. What lies behind the end is white space, but not c. */
static inline __attribute__((always_inline)) u64 cuts64(CyS s, i64 at, i64 len, int c) {
  const i64 rest = len - at;
  u64 m = 0;
  if (cy_s_short(s)) m = cuts16((V)(V2){ s.a, s.b }, c) & ((1u << len) - 1);
  else if (CY_LIKELY(rest >= 64)) { for (int k = 0; k < 64; k += 16) m |= cuts16(vload(PTR(s) + at + k), c) << k; return m; }
  else for (i64 k = 0; k < rest; k += 16)
    m |= (k + 16 <= rest ? cuts16(vload(PTR(s) + at + k), c) : cuts16(vload(PTR(s) + len - 16), c) >> (16 - (rest - k))) << k;
  return c < 0 ? m | ~0ull << rest : m;
}
/* The word from offset `from` to `to`: most words are short and lie inside of a longer text, where all 16 bytes can be read */
static inline __attribute__((always_inline)) CyS word_at(CyS s, i64 len, i64 from, i64 to, i64 conts) {
  if (CY_LIKELY(to - from <= 15 && from + 16 <= len) && !cy_s_short(s)) return cut(rd8(PTR(s) + from), rd8(PTR(s) + from + 8), to - from);
  return str_sub(s, from, to - from, conts);
}
static CyListStr* split_byte(CyS s, int c, i64 max) {
  const i64 len = cy_s_size(s);
  i64 n = 0, from = 0, k = 0;
  if (cy_s_short(s)) n = ones(cuts64(s, 0, len, c)); else n = count_if(PTR(s), len, c);
  if (n > max) n = max;
  CyListStr* l = texts_new(n + 1);
  CyS* out = l->data;
  for (i64 at = 0; k < n; at += 64)
    for (u64 m = cuts64(s, at, len, c); m && k < n; m &= m - 1) {
      const i64 end = at + __builtin_ctzll(m);
      out[k++] = word_at(s, len, from, end, -1);
      from = end + 1;
    }
  out[n] = str_sub(s, from, len - from, -1);
  KEEP(l);
  return l;
}
static CyListStr* split_ascii_space(CyS s, i64 max) {
  const i64 len = cy_s_size(s);
  i64 n = 0, from = -1, k = 0; /* start of the current word */
  u64 before = 1;              /* whether the last byte was space */
  for (i64 at = 0; at < len; at += 64) { const u64 m = cuts64(s, at, len, -1); n += ones(~m & (m << 1 | before)); before = m >> 63; }
  if (!n) return cy_alloc(sizeof(CyListStr), CY_T_LIST_STR);
  if (n > max) n = max + 1;
  CyListStr* l = texts_new(n);
  CyS* out = l->data;
  before = 1;
  for (i64 at = 0; k < n; at += 64) {
    const u64 m = at < len ? cuts64(s, at, len, -1) : ~0ull;
    for (u64 edges = m ^ (m << 1 | before); edges; edges &= edges - 1) {
      const i64 e = at + __builtin_ctzll(edges);
      if (from < 0) {
        from = e;
        if (k < max) continue;
        out[k++] = str_sub(s, from, len - from, 0); /* the rest as it is */
        break;
      }
      out[k++] = word_at(s, len, from, e, 0);
      from = -1;
    }
    before = m >> 63;
  }
  KEEP(l);
  return l;
}

CY_FUNC_FN(CyListStr*, cy_str_split, CY_S(s), CY_S(sep), CY_V(i64, max), CY_V(const CyLoc*, loc)) {
  if (sep.b == CY_S_TAG(0)) cy_raise(CY_E_VALUE, loc, "empty separator");
  if (max < 0) max = INT64_MAX;
  if (sep.b == CY_S_TAG(1) || (!cy_s_has(sep) && cy_s_ascii(s))) {
    CyListStr* r = cy_s_has(sep) ? split_byte(s, (int)sep.a, max) : split_ascii_space(s, max);
    KEEP_TEXT(s);
    return r;
  }
  CyListStr* l = cy_alloc(sizeof(CyListStr), CY_T_LIST_STR);
  const Txt t = OPEN(s), x = OPEN(sep);
  const char* d = t.p;
  i64 i = 0, len = t.n;
  if (cy_s_has(sep)) {
    for (const char* p; max > 0 && (p = find_mem(d + i, len - i, x.p, x.n)) != NULL; max--) {
      list_push(l, str_sub(s, i, p - d - i, -1));
      i = p - d + x.n;
    }
    list_push(l, str_sub(s, i, len - i, -1));
    KEEP_TEXT(sep);
  } else
    for (;; max--) {
      for (int k; i < len && (k = space_len(d + i)) != 0;) i += k;
      if (i == len) break;
      i64 from = i;
      if (max == 0) i = len;
      else while (i < len && ((u8)(d[i] - 33) < 0x80 - 33 || !space_len(d + i))) i++; /* continuation bytes are never space */
      list_push(l, str_sub(s, from, i - from, -1));
    }
  KEEP_TEXT(s);
  return l;
}

/* The next words for a loop over s.split(): about a hundred at a time, so that nobody has to make a list of all of them */
bool cy_split_more(CySplit* x) {
  const CyS s = x->s;
  const i64 len = cy_s_size(s);
  i64 n = 0, from = x->from, at = x->at;
  if (x->done) return false;
  if (x->c >= 0) {
    for (; at < len && n <= CY_SPLIT_ROOM - 65; at += 64)
      for (u64 m = cuts64(s, at, len, x->c); m; m &= m - 1) {
        const i64 end = at + __builtin_ctzll(m);
        x->w[n++] = word_at(s, len, from, end, -1);
        from = end + 1;
      }
    if (at >= len) { x->w[n++] = str_sub(s, from, len - from, -1); x->done = true; }
  } else if (cy_s_ascii(s)) {
    u64 before = x->before;
    for (; at <= len && n <= CY_SPLIT_ROOM - 33; at += 64) {
      const u64 m = at < len ? cuts64(s, at, len, -1) : ~0ull;
      for (u64 edges = m ^ (m << 1 | before); edges; edges &= edges - 1) {
        const i64 e = at + __builtin_ctzll(edges);
        if (from < 0) { from = e; continue; }
        x->w[n++] = word_at(s, len, from, e, 0);
        from = -1;
      }
      before = m >> 63;
    }
    x->before = before;
    x->done = at > len;
  } else { /* white space that is not ASCII */
    if (!x->list) x->list = cy_str_split(s, CY_S_NONE, -1, NULL);
    n = CY_LEN(x->list) - at;
    if (n > CY_SPLIT_ROOM) n = CY_SPLIT_ROOM;
    if (n) memcpy(x->w, x->list->data + at, (size_t)n * sizeof(CyS));
    at += n;
    x->done = !n;
  }
  x->from = from; x->at = at; x->n = n; x->k = 0;
  KEEP_TEXT(s);
  return n > 0;
}

CY_FUNC_FN(CyListStr*, cy_str_splitlines, CY_S(s)) {
  CyListStr* l = cy_alloc(sizeof(CyListStr), CY_T_LIST_STR);
  const Txt t = OPEN(s);
  const u8* d = (const u8*)t.p;
  i64 len = t.n;
  for (i64 i = 0, from = 0; i < len; from = i) {
    i64 end = 0; /* length of the line break */
    for (; i < len; i++) {
      if (len - i >= 16) { /* skip to the next byte that may start a line break */
        V v = vload(t.p + i);
        u64 m = lanes((V)((VU)v < 32) | (V)(v == (i8)0xC2) | (V)(v == (i8)0xE2));
        if (!m) { i += 15; continue; }
        i += __builtin_ctzll(m);
      }
      u8 c = d[i];
      if (c == '\r') end = i + 1 < len && d[i + 1] == '\n' ? 2 : 1;
      else if ((c >= 10 && c <= 12) || (c >= 28 && c <= 30)) end = 1;
      else if (c == 0xC2 && d[i + 1] == 0x85) end = 2;
      else if (c == 0xE2 && d[i + 1] == 0x80 && (d[i + 2] == 0xA8 || d[i + 2] == 0xA9)) end = 3;
      if (end) break;
    }
    list_push(l, str_sub(s, from, i - from, -1));
    i += end;
  }
  KEEP_TEXT(s);
  return l;
}

CY_TEXT_FN(cy_str_join, CY_S(sep), CY_V(CyListStr*, parts)) {
  const i64 n = CY_LEN(parts), m = cy_s_size(sep);
  if (n == 0) return CY_S_EMPTY;
  const CyS* v = parts->data;
  if (n == 1) return v[0];
  i64 len = 0;
  u64 high = cy_s_ascii(sep) ? 0 : CY_S_HIGH; /* is anything not ASCII? */
  for (i64 i = 0; i < n; i++) {
    const CyS s = v[i];
    if (cy_s_short(s)) { high |= s.a | s.b << 8; len += (i64)(s.b >> 56 & 15); }
    else {
      if (CY_S_CONT(s.b)) high = CY_S_HIGH;
      if (CY_UNLIKELY((len += (i64)(s.b & CY_S_SIZE)) > STR_MAX)) too_long(NULL);
    }
  }
  if (m && n > STR_MAX / m) too_long(NULL);
  len += m * (n - 1);
  char few[32], *d = len <= 15 ? few : bytes_new(len), *to = d;
  const char* end = len <= 15 ? few + sizeof few : d + len;
  for (i64 i = 0;; i++) {
    to = put_text(to, end, v[i]);
    if (i == n - 1) break;
    to = put_text(to, end, sep);
  }
  if (len <= 15) return cut(rd8(few), rd8(few + 8), len);
  KEEP_TEXT(sep); KEEP(parts);
  return whole(d, len, high & CY_S_HIGH ? count_conts(d, len) : 0);
}

CY_TEXT_FN(cy_str_replace, CY_S(s), CY_S(from), CY_S(to), CY_V(i64, max)) {
  if (max < 0) max = INT64_MAX;
  const Txt t = OPEN(s), x = OPEN(from), y = OPEN(to);
  const char *p = t.p, *end = p + t.n, *q = p;
  if (max == 0 || (x.n && !(q = find_mem(p, t.n, x.p, x.n)))) return s;
  if (x.n == 1 && y.n == 1 && max == INT64_MAX) {
    const char a = x.p[0], b = y.p[0];
    if (t.n <= 15) {
      const V v = (V)(V2){ s.a, s.b }, m = v == (i8)a;
      const V2 w = (V2)((v & ~m) | ((i8)b & m));
      return cut(w[0], w[1], t.n);
    }
    i64 n = t.n, i = 0;
    char* d = bytes_new(n);
    for (; n - i >= 16; i += 16) { V v = vload(p + i), m = v == (i8)a; vstore(d + i, (v & ~m) | ((i8)b & m)); }
    for (; i < n; i++) d[i] = p[i] == a ? b : p[i];
    KEEP_TEXT(s);
    return CY_SL(d, (s.b & ~CY_S_ROOM) | CY_S_WHOLE);
  }
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_reserve(&sb, t.n + (y.n > x.n ? y.n : 0));
  while (max > 0 && q) {
    cy_sb_lit(&sb, p, q - p);
    cy_sb_str(&sb, to);
    max--;
    if (x.n) {
      p = q + x.n;
      q = find_mem(p, end - p, x.p, x.n);
    } else { /* `to` goes before every character and at the end */
      p = q;
      if (q == end) break;
      int k;
      decode(q, &k);
      q += k;
    }
  }
  cy_sb_lit(&sb, p, end - p);
  KEEP_TEXT(s); KEEP_TEXT(from); KEEP_TEXT(to);
  return cy_sb_finish(&sb);
}

/* ------------------------------------------------------------------ Unicode properties (15.0, as in Python 3.12) */

enum { U_ALPHA = 1, U_DECIMAL = 2, U_DIGIT = 4, U_NUMERIC = 8, U_SPACE = 16, U_UPPER = 32, U_LOWER = 64, U_TITLE = 128, U_PRINT = 256,
       U_IGNORABLE = 512, U_SPECIAL = 1024, U_CASED = U_UPPER | U_LOWER | U_TITLE };
enum { UPPER, LOWER, TITLE, CAPITALIZE };

/* Generated by tests/rt/test_str.c (see "table generator" there). Little-endian base-32 varints, characters from '#' on ('~' is '?',
   '}' is '\'): records (flags, then zigzag upper, lower and title deltas), characters with a special mapping (distance from the
   previous one, then three times: length and zigzag deltas), and runs of equal characters covering all of Unicode (record, length).
   Records 0 and 1 are "X, x is next" and "x, X is before"; record 2 stands for that pair repeated `length` times. */
static const char uc_data[] =
  "F)D,#%#D-$#$########D+###C+###C;###D-###K+###L+###Q+###D;###D,###DM$###D=###C3###O+###D-3#3D,#2#3###D,#C%#D-b$#b$DO$"
  "###D,#'%D/$%#D-&#$D,#Q%#D-P%#P%D,#W0#D-V0#V0D,#CI1#D-bH1#bH1C,###D,#]/#D,#I0#D-G+#G+D,#F+#D-}/#}/D-KWU%#KWU%D-H0#H0D"
  ",#C'#D-b&#b&D,#3#D-2#2D-b'#b'D-1#1D,#0#D,#C&#D-b%#b%D-C_(##D,#b^(#D,#JWU%#D,#S%#D-R%#R%S+###D-QQ$#QQ$D-U*#U*DL$###D-"
  "R1#R1D,#T*#D-Z5#Z5D-I/#I/D,#G0#D,#_/#D,#a'#D,#W/#D,#Y/#D,#a/#D-E)#E)D,#E0#D-I-#I-D,#M0#D,#O0#D,#U0#D,#Y0#D-S&#S&D-`'"
  "#`'D,#D)#D,#R&#D,#YE8#D,#H-#D,#SE8#D-aF8#aF8D,#H/#D,#M'#D,#Q'#D-aD8#aD8D-[D8#[D8D-_D8#_D8D-F0#F0D-^/#^/D-V/#V/D-X/#X"
  "/D-aWU%#aWU%D-YWU%#YWU%D-`/#`/D-SUU%#SUU%D-D0#D0D-Qb7#Qb7D-EWU%#EWU%D-]b7#]b7D-L0#L0D-N0#N0D-Qa7#Qa7D-IWU%#IWU%D-WUU"
  "%#WUU%D-L'#L'D-T0#T0D-P'#P'D-X0#X0D-MTU%#MTU%D-GTU%#GTU%C=K(#K(D,#K*#D,#O%#D,#M%#D,#a&#D-N%#N%D-L%#L%D-`$#`$D-`&#`&D"
  "-^&#^&D-T&#T&D-`%#`%D-N&#N&D-N(#N(D-J*#J*D,#Z&#D-b(#b(D,#C(#D,#A#D-@#@D,#C`N%#D-^I/#^I/D-}I/#}I/D-JI/#JI/D-FI/#FI/D-"
  "HI/#HI/D-ZH/#ZH/D-LE/#LE/D-G_G%#G_G%D-KCH%#KCH%D-OQ*#OQ*D-SFH%#SFH%D-X&#X&D,#`^1#D-W'#W'D-O(#O(D-K)#K)D-C+#C+D-C*#C*"
  "D-_*#_*D,#V'#D-LE1#LE1D,#N(#D,#J)#D,#b)#D,#b*#D,#^*#D,#}X1#D,#`N3#D,#NG3#D,#[$#D-Z$#Z$K,#C$#K-B#BC,#W$#C-V$#V$D,#Pb7"
  "#D,#NQ*#D,#Pa7#D-XE8#XE8D-RE8#RE8D,#ZD8#D,#}b7#D,#`D8#D,#^D8#D,#`F8#D,#JCH%#D,#RUU%#D-C&#C&D,#`WU%#D,#XWU%#D,#DWU%#D"
  ",#FTU%#D,#VUU%#D,#LTU%#D,#C]$#D,#b%#D,#HWU%#D,#RFH%#D-b}$#b}$D-b_N%#b_N%D,#G%#D-F%#F%J&b)%Z+Z+$#%Z+Z)T%$#%P/Q@$#<%I:"
  "X2$#%I:X2J(%N=[4$#%N=[4C0&5R+`+$#&5R+`+C$&8R-`-$#&8R-`-Z1%F(L&$#%F(,RK)%^G2LY0$#%^G2LY0$%HG2`[0$#%HG2`[0$%DG2^[0$#%D"
  "G2^[0$%bF2`[0$#%bF2`[0$%TH2Z`0$#%TH2Z`0Y(%X]0}F1$#%X]0}F1%&}]0`F1FH1$#&}]0`F1FH1%&`]0DG1HH1$#&`]0DG1HH1%&D^0HG1JD1$#"
  "&D^0HG1JD1M$%R*Pa0$#$3$%R*Ra0$#$3$%R*Ta0$#$3$%R*Va0$#$3$%R*Xa0$#$3$%R*Za0$#$3$%R*}a0$#$3$%R*^a0$#$3$%b*`a0$2$#$%b*ba"
  "0$2$#$%b*Db0$2$#$%b*Fb0$2$#$%b*Hb0$2$#$%b*Jb0$2$#$%b*Lb0$2$#$%b*Nb0$2$#$%R)Pb0$#$3$%R)Rb0$#$3$%R)Tb0$#$3$%R)Vb0$#$3$"
  "%R)Xb0$#$3$%R)Zb0$#$3$%R)}b0$#$3$%R)^b0$#$3$%b)`b0$2$#$%b)bb0$2$#$%b)DC1$2$#$%b)FC1$2$#$%b)HC1$2$#$%b)JC1$2$#$%b)LC1"
  "$2$#$%b)NC1$2$#$%R&PC1$#$3$%R&RC1$#$3$%R&TC1$#$3$%R&VC1$#$3$%R&XC1$#$3$%R&ZC1$#$3$%R&}C1$#$3$%R&^C1$#$3$%b&`C1$2$#$%"
  "b&bC1$2$#$%b&DD1$2$#$%b&FD1$2$#$%b&HD1$2$#$%b&JD1$2$#$%b&LD1$2$#$%b&ND1$2$#&%3TD1$#%3}I1$%FE1VD1$#$5$%^E1XD1$#%^E1`I"
  "1%%LE1JJ1$#%LE1JJ1$&NE1LJ1^D1$#&NE1LJ1FJ1(%XE1HE1$4$#)%3TE1$#%3}J1$%ZE1VE1$#$5$%XF1XE1$#%XF1`J1%%`E1JK1$#%`E1JK1$&bE"
  "1LK1^E1$#&bE1LK1FK1(%LF1HF1$4$#)&TF1VO1FP1$#&TF1VO1FP1$&VF1XO1FP1$#&VF1XO1FP1&%}F1JL1$#%}F1JL1$&^F1`O1LL1$#&^F1`O1LL"
  "1.&}F1VP1FQ1$#&}F1VP1FQ1$&^F1XP1FQ1$#&^F1XP1FQ1$%HG1DP1$#%HG1DP1%%DG1JM1$#%DG1JM1$&FG1`P1LM1$#&FG1`P1LM1.%3TH1$#%3}M"
  "1$%VG1VH1$#$5$%LI1XH1$#%LI1`M1%%}G1JN1$#%}G1JN1$&^G1LN1^H1$#&^G1LN1FN1(%HH1HI1$4$#G[Y$%VN`&VN`&$#%VN`&VL`&$%XN`&RN`&"
  "$#%XN`&RL`&$%ZN`&NN`&$#%ZN`&NL`&$&}N`&}N`&VN`&$#&}N`&}L`&VL`&$&^N`&^N`&RN`&$#&^N`&^L`&RL`&$%FN`&DN`&$#%FN`&DL`&$%HN`"
  "&FN`&$#%HN`&FL`&0%`_]&}_]&$#%`_]&}}]&$%b_]&``]&$#%b_]&`]]&$%D`]&V`]&$#%D`]&V]]&$%R_]&b_]&$#%R_]&b}]&$%H`]&V`]&$#%H`]"
  "&V]]&Ca%&,6(&16'Y$$())$())$($--)$()7=(&)$($)$8=('&)6$&=6$(*)$($*$(%2$($)$(%3%)$Z$$($)%3$*$($+&($7:($7*0$8:($8*[$$%;}"
  "$$]$$%&*$%+0$%:^$$%&_$$`$$a$$%%b$$%$D$%%$*$C%$D%$E%$%$D$$F%$G%$E$$H%$%$I%$*$E$$J%$F$$K%$%&~$%$~$*%%$~$%$L%%%%M%$%$*$"
  "'$%$*$N%$'':$;$<$:$;$<$:$;$<$%+O%$%,0$:$;$<$%$P%$Q%$%7G$$*$%,*)R%$%$S%$T%$U%%%$V%$W%$X%$%(Y%$Z%$[%$}%$]%$*$H$%*$^%$*"
  "$_%$`%$*&H$$a%$*$b%$*$C&$I$$*$D&$J$$I$$E&$F&$*%J$$*$G&$H&$*%I&$**J&$*%@$*$K&$@$*&L&$@$M&$N&%O&$*(P&$*$'$*+Q&$R&$*41,"
  ".*1%)'./)11()*.$)$.$)Y%S&$)M$%%.$)$%$&%1$F$&($T&$&')%U&$)$V&&&$K$$&$W&%0$74&$7,X&$Y&&0$84Z&$8,L$$[&%M$$}&$]&$/&^&$_&"
  "$N$$%/`&$O$$P$$a&$b&$C'$($%$Q$$%$*$G$&D'37C$8C$O$3%4($)*%>E'$%*F'$%S$&$R$I$&%.$(()$*$S$I$0$*$(%&%(&&$)P$($)$($)%($)%"
  "($)$&+'>&'''($)$&.2)(-).($2$(&'C$.$'-)8--(''%)$'F&($'$)*2$($)).%)%($)''%--'&(%'$(1&$2$'$)$'A)>&%'}%).'$&1--'D$),.%('"
  ".$&%)$(%'9)'.$),.$)&.$)(&%(2&$'<)&&%($&$'.&(';)$')&$2%&))+'L$.$);2$)C$($'Y$)$($)$'$(&)+(')$(%'$)*'-)%(%--($.$'2)$(%&"
  "$'+&%'%&%'9&$'*&$'$&&''&%)$'$(&)'&%(%&%(%)$'$&+($&''%&$'&)%&%--'%(%+)(%'$($)$&%)%($&$')&''%&%'9&$'*&$'%&$'%&$'%&%)$&"
  "$(&)%&')%&%)&&&)$&*''&$'$&*--)%'&)$($&-)%($&$',&$'&&$'9&$'*&$'%&$'(&%)$'$(&)(&$)%($&$(%)$&%'$&2'%)%&%--(%&*'$))&$)$("
  "%&$'+&%'%&%'9&$'*&$'%&$'(&%)$'$($)$($)'&%(%&%(%)$&*)%($&''%&$'&)%&%--($'$+)&-)$'$&$')&&'&&$''&&'%&$'$&$'%&&'%&&'&&&'"
  "/&'(%)$(%&&(&&$(&)$&%'$&)($&1--+&(+&()$(&)$'+&$'&&$':&$'3&%)$'$)&('&$)&&$)'&*)%&$'&&%'$&%'%)%&%--&*($+*($'$)$(&'+&$'"
  "&&$':&$'-&$'(&%)$'$($)$((&$)$(%&$(%)%&*(%&)'%&$'%)%&%--&$'%($&/)%(%',&$'&&$'L$)%'$(&)'&$(&&$(&)$'$($&''&($+*'&)%&%--"
  "+,($')&$)$(%&$'5&&';&$',&$'$&%'*&&)$&'(&)&&$)$&$(+&)--&%(&&/'S$)$'%)*&'($').$)+($--(%&H$'%&$'$&$'(&$';&$'$&$'-)$'%),"
  "'$&%'(&$.$&$)*&$--&%''&C$'$(:)%()--+-($)$($)$($)$()'+&$'G$&')1($)(($)%'().&$)G$&$(+)$()&$(0&H$'N$(%)'($))($)%(%)%'$-"
  "-()')(%)%'')&'$(&'%(*'&)''0)$(%)%())$'$($--(&)$(%AI$&$A$&(A$&%T$N$($1$T$&'L-&$''&%'*&$'$&$''&%'L$&$''&%'D$&$''&%'*&$"
  "'$&$''&%'2&$'}$&$''&%'F%&%)&(,3,+.&&'3(-&)G'S%M$)&%N$)&%($'O6(%'46$'=(%&&'N%(&+&'+&*'5)&($&,'6)%(&&,'5)%&/'0&$'&&$)%"
  "&/'W$)%($)*(+)$(%).(&.$(''$)$&%--&)+-&)(.)&2$)$--&)'F$.$'X$&*'()%'E$)$'$&('I%&-'B&$)&(')%(&&'(%)$())&&'($&&(%--'A&%'"
  "(&.'O$&''=&)--3$&&(E$':)%(%)$&%(%'X$($)$($)*&$)$($)$(%)+())-&%)$--&)--&)(*.$()&%)B&T$)'($'R$)$($)(($)$(()$(%'+&&--(4"
  "),(.&$)%($'A($)'(%)%($)&'%--'O$)$($)%(&)$($)&(%&+(''G$(+)+(%)%&&((--&&'&--'A.)(%H'$I'$J'$K'%L'$M'$N'$O'$&*U$N$&%U$&("
  "+&+)&($)0($)*'')$'))$'%($)%'$&(*O$1b$*01$P'$*&Q'$*3R'$*/1H$)C%%N%0(S'$*%T'$*$%S$4+5+4)&%5)&%4+5+4+5+4)&%5)&%0$4$0$4$"
  "0$4$0$4$&$5$&$5$&$5$&$5$4+5+U'%V''W'%X'%Y'%Z'%&%0+9+0+9+0+9+4%0&&$0%5%['%9$)$}'$)&0&&$0%]''9$)&4%0%&%0%5%^'%&$)&4%0&"
  "P$$0%5%_'%Q$$)&&%0&&$0%`'%a'%9$)%&$6.2((+)%(-)$(%)$6%2(6$(R$6$2(&$2-3$1$&%3)((1$3-((&$10&&(D$&2)D$&2(%/$('/$(%*$/&*%"
  "/&*$($/$(&/(()/$($b'$($/$($C($D($/%($*$/%E($/$*$''*$(%*%/%((/$*'('F($($+3G(3H(3+&%$+((%&'(Z7&<(.&83,+.3,+.3,+.(=I(=J"
  "(=3$+-3,+$3$(Y63,+$3,+$3,+$(CB&%(C$&$(L&R$S$S$S$%$K($L($M($N($O($%&P($Q($R($S($*$%$*$%$*(1%T(%%U$*$()%%)&%$&(('+$(%B"
  "I$&$B$&(B$&%'[$&*.$($&1)$':&,'*&$'*&$'*&$'*&$'*&$'*&$'*&$'*&$)C$(R$.$(Q$&E$(=&$(}%&/(Y)&=(/&'6$('.$'$+$(<+,)'(&.((%+"
  "&.$'$(&&$'Y%&%)'.%'$($']%($.&'$&('N$&$'a%&$(%+'(-'C$(G$&/'3(B&$+-(A++($+2(C$+-(J$+2(C-'(,$'`&,$'I@,$'E<,$'UV'(C%,$'%"
  ",$'&,$'$,$'V%,$'Q$,$'*,$'$,$'K$,%'A,$'+,$'G$,$'E&,$'V/,$'D%,$'E$,$'$,$'$,$'V1,$'$,&'),$'W&,''Y;,$'X3,$'*,$'CO$,$'F',"
  "%'/,&'$,$'PB,$'P%,$'HG$,$'V}$,$'RG$,$'J:,$'JS%,$'H@,$'DG%,$'',$'_&,$'SJ%,$'G$,$'(,$'N$,$'`&,$'aK%.$'ZF$&&(Z$&,'K$.)("
  "%'O+.$(&'3--'%&7%:'$)'($)-($.$%11%)%'I%+-)%()&+):.,)%%**%%B1$*+%%U($%(.$)%%$V($*$'$%%W($*$%-V$$X($Y($Z($V$$*$[($}($]"
  "($^($%+_($`($a($%%&(%$&$*$&$*$%%&;1&%$'$1%*$'*)$'&)$'')$':(%)%(()$&&+)('&)'W$('&+(%'U$(3)%&+(%--&))5')(&'$($'%)$--'~"
  ")+(%':).(%&.($'@&&)&($'R$)$(%)'(%)%(3&$.$--&'(%'()$.$',--'(&$'L$))(%)%(%)%&,'&)$'+)$($&%--&%(''3.$')(&'$($)$($'U$)$'"
  "$)&'%)%'()%'$)$'$&;'%.$(%'.($)%(''$.%($)$&-')&%')&%')&,'*&$'*&$*F$b($**)$1'*,1$)%&'C)S%'F$(%)$(%)$(')$&%--&)'G`-&/':"
  "&''T$&GK+'N&,$'*,$'',$'}$,$'A,$'$,$'L$,$'S&&%'M&&I$0*&/0(&('$)$'-($'0&$'(&$'$&$'%&$'%&$'O&)4&3'N.(5'C%&%'Y$&*($&C$'/"
  "(')3(&)$()&))3(E$)$&$($)$(4&$('&''(&$'J'&%2$&$())$())$($--)$()7=(&)$($)$8=(.'-.$'P$.%'B&&')&%')&%')&%'&&&(&)$(&&$(*&"
  "-2&(%&%'/&$'=&$'6&$'%&$'2&%'1&E$'^&&((&&'+P$&&(,+}$(4+%(&&$(0&&($&R$(P$)$&E''@&&'T$&2)$+>&''C$+'&,'7+$'++$&('I$)(&('"
  "A&$($'G$&''+($+(&M$W$K$X$K$'Q%&%--&)W$G$&'X$G$&''K$&+'W$&.($=.&$=2&$=*&$=%&$>.&$>2&$>*&$>%&F%'Z,&,'9&-'+&;1$.%1&&$1M"
  "$&$1,&H%')&%'$&$'O$&$'%&&'$&%':&$($++':(%+*'B&++,&S$'6&$'%&(+('9+)&&($'=&(($&C%'[$&'+%'%+3&%+Q$'$)&&$)%&()'''&$'&&$'"
  "@&%)&&')$3'+(&*(,&*'@+%($'@+&&C$'+($'~)%&'+((*&,'Y$&&(*'9&%++'6&(++'5&*('&/+*&S%'L%&Z$K$V$&0L$V$&*+)'G$)'&+--&I,3,+9"
  "&$'M$&$)%($&%'%&N%)&'@+-'$&+'9).+'((&9'5)'('&I$'8+*&7':&,($)$($'X$)2(*&'3,+.--)$'%)%'$&,)&($'P$(&)'(%)%(%2$(')$&-2$&"
  "%'<&*--&))&'G$)(($)+&$--(''$(%'$&+'F$)$(%'$&,)%($'S$(&),(%''(')'(%)$--'$($'$(&&$+7&.'5&$'<(&)&(%)$($)%())$'%)$&a$'*&"
  "$'$&$''&$'2&$'-($&)'R$)$(&)+&(--&))%(%&$'+&%'%&%'9&$'*&$'%&$'(&$)%'$(%)$('&%(%&%(&&%'$&)($&('((%&%)*&&)(&N''X$(&)+(%"
  ")&($)$''((--(%&$($)$'&&A'S$(&))($)$(')%($)%'%($'$&+--&I('R$(&)'&%(')%($)%(:'')%&E$'S$(&)+(%)$($)%(&'$&.--&)(0&6'N$)$"
  "($)$(%))($)$'$($&)--&Y$'>&%)&(%)'($)(&'--+%(''*&}('O$(&),($)%($&G&7C$8C$--+,&/'+&%'$&%'+&$'%&$';()&$(%&%)%($)$'$($'$"
  "($)$(&&,--&I%'+&%'J$(&)'&%)%(')$'$($'$($&>'$)-'K$))($'$)'(+)$&+'$))(%)&'Q$)0($)%(&'$((&0'L%&*(-&Y*',&$'H$($)*&$))($)"
  "$'$((&---+6&&(%'A&%)9&$($)*($)%($)%&L%'*&$'%&$'I$))&&)$&$)%&$)*'$)$&+--&)')&$'%&$'C$((&$)%&$(%)$($)$'$&*--&Y,'6)%('&"
  "*)%'$($'0&$'E$(%)(&&(%)$($)$(0--&Y%'$&2+8(@&0($']~&I&+R&&$((&.'G)&OU%'D&(%&0'SD$23)$'))2&M`&'J5&}P+'}4&*'B&$--&'(%'R"
  "%&$--&)'A&%)(($&-'S$)*(,.'(%&---&$+*&$'8&('6&S87C$8C$+:('&H&'N%&')$'$(Z$&*)'.0&C%.%($.$)$&.(%&1'[b(&+'YI$&M$',&JZ+.'"
  "&$.*&$.%&$'F,&2'$&@'&&%'$&1''&+'O/&GK%'N&&('0&&',&*'-&%($)%($2'&_U')Q$&%):&,(W&&_$(Y*&-(J$&%(a$)&(,2+)+(%)*(A)'(`$&8"
  "(E%)&($&]&+7&/+7&/(Z%&,+<&J'/=*=/=**&$*5/=*=/$&$/%&%/$&%/%&%/'&$/+*'&$*$&$**&$*./=*=/%&$/'&%/+&$/*&$*=/%&$/'&$/(&$/$"
  "&&/*&$*=/=*=/=*=/=*=/=*=/=*=/=*~&%/<($*<($*)/<($*<($*)/<($*<($*)/<($*<($*)/<($*<($*)/$*$&%-U$(C3)Z$(')U$(+)$(1)$(*&2"
  ")(&$)2&SE$*-'$*7&)*)&X))*&$)4&%)*&$)%&$)(&(1a$&D$)$&S&'P$&&)*.*&%--&''$($&C-'A)$&4'O$)'--&(($&S1'>.$)'--&I:'*&$''&$'"
  "%&$'2&$'H)&%+,)*&L$D)E$E)E$)*.$&'--&'(%&T;+^$($+&($+'&O%+P$($+2&E)''&$'>&$'%&$'$&%'$&$'-&$''&$'$&$'$&)'$&''$&$'$&$'$"
  "&$'&&$'%&$'$&%'$&$'$&$'$&$'$&$'$&$'%&$'$&%''&$'*&$''&$''&$'$&$'-&$'4&('&&$'(&$'4&W$(%&Q+(O$&'(G&&/(2&%(2&$(2&$(H$&-3"
  ".+%(F$C$=()C$=()C$=(G$&[$(@&0(O$&'(,&*(%&1()&]'(^*)(([9&'(4&&(0&&(Z&&'(b%&)(/&'($&2(/&'([$&+(-&)(K$&+(A&%(%&Q%(W-&/("
  "1&%(0&&(,&*(Q$&$(*&+(1&'(,&*(,&*(V'&$(Z$&H$--&IC$'$,$'E&,$'`&,$'a$,$'KC%,$'[%,$'+,$'2,$'P-,$'5,$'>,$'YF),$'JS$,$'EO'"
  ",$'T],,$'UF4&C$']D'&)'a)&%'EW(&1'TL*&bC&'S',$'P/&ER$'N]'&('CF'&TEZ82$&A2C&&C')S*&SSb(";
#define UC_RECORDS 195
#define UC_SPECIALS 103
#define UC_RUNS 3008

typedef struct UcRec { u32 flags; i32 delta[3]; } UcRec;
typedef struct UcSpecial { u32 cp, to[3][3]; } UcSpecial; /* zero-terminated when shorter than 3 */
typedef struct UcTables {
  UcRec rec[UC_RECORDS];
  UcSpecial special[UC_SPECIALS];
  u32 run[UC_RUNS];             /* first code point << 8 | record */
  u16 page[0x1101];             /* the run that holds code point i << 8 */
} UcTables;
static const void* uc_made;     /* the UcTables of all threads, see cy_table_ready() */

static u32 uc_next(const char** p) {
  u32 v = 0, c;
  int shift = 0;
  do {
    c = (u32)(**p == '~' ? '?' : **p == '}' ? '\\' : **p) - '#';
    v |= (c & 31) << shift;
    shift += 5; ++*p;
  } while (c & 32);
  return v;
}
static i32 uc_delta(const char** p) { u32 z = uc_next(p); return (i32)(z >> 1) ^ -(i32)(z & 1); }

static CY_COLD const UcTables* uc_load(void) {
  UcTables* t = cy_table_room(sizeof *t);
  const char* p = uc_data;
  uc_next(&p);
  for (int i = 0; i < UC_RECORDS; i++) {
    t->rec[i].flags = uc_next(&p);
    for (int k = 0; k < 3; k++) t->rec[i].delta[k] = uc_delta(&p);
  }
  uc_next(&p);
  u32 cp = 0;
  for (int i = 0; i < UC_SPECIALS; i++) {
    t->special[i].cp = cp += uc_next(&p);
    for (int k = 0; k < 3; k++) for (int j = 0, n = (int)uc_next(&p); j < n; j++) t->special[i].to[k][j] = cp + (u32)uc_delta(&p);
  }
  uc_next(&p);
  cp = 0;
  u32 page = 0;
  for (u32 i = 0; i < UC_RUNS; i++) {
    u32 r = uc_next(&p), n = uc_next(&p);
    t->run[i] = cp << 8 | r;
    cp += r == 2 ? n * 2 : n;
    for (; page << 8 < cp; page++) t->page[page] = (u16)i;
  }
  t->page[0x1100] = UC_RUNS - 1;
  return cy_table_ready(&uc_made, t, sizeof *t);
}
static inline const UcTables* uc_tables(void) {
  const UcTables* t = __atomic_load_n(&uc_made, __ATOMIC_ACQUIRE);
  return CY_LIKELY(t != NULL) ? t : uc_load();
}

/* Index of the run that holds c */
static u32 uc_find(const UcTables* t, u32 c) {
  u32 lo = t->page[c >> 8], hi = t->page[(c >> 8) + 1], key = c << 8 | 255;
  while (lo < hi) { u32 mid = (lo + hi + 1) / 2; if (t->run[mid] <= key) lo = mid; else hi = mid - 1; }
  return lo;
}
/* The record of c. *near is the run used last (0 = none yet), where the next character of a text usually is as well. */
static inline const UcRec* uc_get_near(u32 c, u32* near) {
  const UcTables* t = uc_tables();
  if (!*near || c < t->run[*near] >> 8 || *near + 1 == UC_RUNS || c >= t->run[*near + 1] >> 8) *near = uc_find(t, c);
  u32 run = t->run[*near], r = run & 255;
  return &t->rec[r == 2 ? (c - (run >> 8)) & 1 : r];
}
static const UcRec* uc_get(u32 c) { u32 near = 0; return uc_get_near(c, &near); }

static inline u32 char_flags(u32 c, u32* near) {
  if (c >= 128) return uc_get_near(c, near)->flags;
  if ((c | 32) - 'a' < 26) return U_ALPHA | (c & 32 ? U_LOWER : U_UPPER);
  if (c - '0' < 10) return U_DECIMAL | U_DIGIT | U_NUMERIC;
  return ascii_space(c) ? U_SPACE : 0;
}

/* The same questions for 16 bytes of ASCII at once: bit k of the result is the answer for byte k */
#define AMONG(x, lo, hi) ((V)((x) > (i8)((lo) - 1)) & (V)((x) < (i8)((hi) + 1)))
static inline __attribute__((always_inline)) u64 class16(V v, int what) {
  const V letter = v | (i8)32;
  switch (what) {
    case 0: return lanes(AMONG(v, '0', '9'));
    case 1: return lanes(AMONG(letter, 'a', 'z'));
    case 2: return lanes(AMONG(letter, 'a', 'z') | AMONG(v, '0', '9'));
    case 3: return lanes((V)(v == (i8)' ') | AMONG(v, 9, 13) | AMONG(v, 28, 31));
    case 4: return lanes(AMONG(v, 'A', 'Z'));
    default: return lanes(AMONG(v, 'a', 'z'));
  }
}
static inline __attribute__((always_inline)) bool ascii_is(CyS s, int what) {
  const i64 n = cy_s_size(s);
  const int other = what == 4 ? 5 : 4;
  if (cy_s_short(s)) {
    const V v = (V)(V2){ s.a, s.b };
    const u64 all = (1u << n) - 1, m = class16(v, what) & all;
    return what < 4 ? n && m == all : m && !(class16(v, other) & all);
  }
  bool seen = what < 4;
  for (i64 i = 0; i < n; i += 16) {
    const V v = vload(PTR(s) + (i + 16 <= n ? i : n - 16));
    const u64 m = class16(v, what);
    if (what < 4) { if (m != 0xFFFF) return false; }
    else { if (class16(v, other)) return false; seen |= m != 0; }
  }
  return seen;
}

CY_FUNC_FN(bool, cy_str_is_slow, CY_S(s), CY_V(int, what)) {
  static const u16 every[6] = { U_DIGIT, U_ALPHA, U_ALPHA | U_DECIMAL | U_DIGIT | U_NUMERIC, U_SPACE, 0, 0 };
  if (CY_LIKELY(cy_s_ascii(s))) {
    bool r = false;
    switch (what) {
      case 0: r = ascii_is(s, 0); break;
      case 1: r = ascii_is(s, 1); break;
      case 2: r = ascii_is(s, 2); break;
      case 3: r = ascii_is(s, 3); break;
      case 4: r = ascii_is(s, 4); break;
      default: r = ascii_is(s, 5);
    }
    KEEP_TEXT(s);
    return r;
  }
  const Txt t = OPEN(s);
  u32 need = every[what], bad = what == 4 ? U_LOWER | U_TITLE : what == 5 ? U_UPPER | U_TITLE : 0, seen = 0, near = 0;
  for (i64 i = 0; i < t.n;) {
    int k;
    u32 f = char_flags(decode(t.p + i, &k), &near);
    if ((need && !(f & need)) || f & bad) return false;
    seen |= f;
    i += k;
  }
  return seen & (what == 4 ? U_UPPER : what == 5 ? U_LOWER : need);
}

/* Capital sigma becomes a final sigma after a cased letter and not before one, looking past ignorable characters. */
static bool final_sigma(Txt s, i64 i) {
  int k;
  u32 f = 0;
  for (i64 j = i; j > 0;) {
    do j--; while (!is_lead(s.p[j]));
    f = uc_get(decode(s.p + j, &k))->flags;
    if (!(f & U_IGNORABLE)) break;
    f = 0;
  }
  if (!(f & U_CASED)) return false;
  for (i64 j = i + 2; j < s.n; j += k) {
    f = uc_get(decode(s.p + j, &k))->flags;
    if (!(f & U_IGNORABLE)) return !(f & U_CASED);
  }
  return true;
}

static inline void sb_char(CySB* sb, u32 c) {
  sb_room(sb, 4);
  sb->len += encode(c, sb->p + sb->len);
}

/* All ones where an ASCII byte is one of the 26 letters starting at a */
static inline V letters(V v, char a) { return (V)((VU)v - (u8)a < 26); }
/* 0x20 in every byte of an ASCII word that is one of these letters */
static inline u64 letter_bits(u64 x, char a) {
  const u64 ones = 0x0101010101010101ull;
  return ((x + ones * (u64)(128 - a)) & ~(x + ones * (u64)(128 - a - 26)) & CY_S_HIGH) >> 2;
}

static CyS recase(CyS s, int how) {
  const Txt t = OPEN(s);
  const char* p = t.p;
  i64 n = t.n, i = 0;
  if (cy_s_ascii(s)) {
    const char from = how == UPPER ? 'a' : 'A';
    if (how <= LOWER && n <= 15) return CY_SS(s.a ^ letter_bits(s.a, from), s.b ^ letter_bits(s.b & LOW56, from));
    if (how <= LOWER) { /* skip what is already right, often everything */
      while (n - i >= 16 && !vhigh(letters(vload(p + i), from))) i += 16;
      if (n - i < 16 && !vhigh(letters(vload(p + n - 16), from))) return s;
    }
    char few[16], *d = n <= 15 ? few : bytes_new(n);
    if (how <= LOWER) {
      copy(d, p, i);
      for (; i < n; i += 16) {
        i64 at = i < n - 16 ? i : n - 16;
        V v = vload(p + at);
        vstore(d + at, v ^ (letters(v, from) & (i8)32));
      }
    } else {
      for (bool cased = false; i < n; i++) {
        bool letter = (u8)((p[i] | 32) - 'a') < 26;
        d[i] = !letter ? p[i] : cased ? p[i] | 32 : p[i] & ~32;
        cased = how == CAPITALIZE || letter;
      }
      if (n <= 15) return short_at(few, n);
    }
    KEEP_TEXT(s);
    return whole(d, n, 0);
  }
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_reserve(&sb, n + 8);
  u32 near = 0;
  for (bool cased = false; i < n;) {
    int k, to = how <= LOWER ? how : cased ? LOWER : TITLE;
    u32 c = decode(p + i, &k);
    if (k == 1) {
      bool letter = (c | 32) - 'a' < 26;
      cased = how == CAPITALIZE || letter;
      sb_room(&sb, 1);
      sb.p[sb.len++] = (char)(!letter ? c : to == LOWER ? c | 32 : c & ~32u);
      i++;
      continue;
    }
    const UcRec* r = uc_get_near(c, &near);
    cased = how == CAPITALIZE || r->flags & U_CASED;
    if (c == 0x3A3 && to == LOWER) sb_char(&sb, final_sigma(t, i) ? 0x3C2 : 0x3C3);
    else if (CY_LIKELY(!(r->flags & U_SPECIAL))) sb_char(&sb, c + (u32)r->delta[to]);
    else {
      const UcSpecial* x = uc_tables()->special;
      while (x->cp != c) x++;
      for (int j = 0; j < 3 && x->to[to][j]; j++) sb_char(&sb, x->to[to][j]);
    }
    i += k;
  }
  KEEP_TEXT(s);
  return cy_sb_finish(&sb);
}

CY_TEXT_FN(cy_str_upper, CY_S(s)) { return recase(s, UPPER); }
CY_TEXT_FN(cy_str_lower, CY_S(s)) { return recase(s, LOWER); }
CY_TEXT_FN(cy_str_title, CY_S(s)) { return recase(s, TITLE); }
CY_TEXT_FN(cy_str_capitalize, CY_S(s)) { return recase(s, CAPITALIZE); }

/* ------------------------------------------------------------------ trimming and padding */

CY_TEXT_FN(cy_str_strip, CY_S(s), CY_S(chars), CY_V(int, sides)) {
  const Txt t = OPEN(s), x = OPEN(chars);
  const bool white = !cy_s_has(chars);
  const char* d = t.p;
  i64 lo = 0, hi = t.n;
  u64 set[2] = { 0, 0 }; /* the ASCII members of chars */
  for (i64 i = 0; i < x.n; i++) { u8 c = (u8)x.p[i]; if (c < 128) set[c >> 6] |= 1ull << (c & 63); }
#define STRIP_LEN(at) ({ const char* p_ = (at); u8 c_ = (u8)*p_; int k_ = 1; \
    if (white) k_ = space_len(p_); \
    else if (c_ < 128) k_ = (int)(set[c_ >> 6] >> (c_ & 63) & 1); \
    else { decode(p_, &k_); if (!find_mem(x.p, x.n, p_, k_)) k_ = 0; } k_; })
  if (sides & 1) for (int k; lo < hi && (k = STRIP_LEN(d + lo)) != 0;) lo += k;
  if (sides & 2)
    while (lo < hi) {
      i64 j = hi - 1;
      while (!is_lead(d[j])) j--;
      if (!STRIP_LEN(d + j)) break;
      hi = j;
    }
  return str_sub(s, lo, hi - lo, -1);
}

static void sb_fill(CySB* sb, const char* fill, int k, i64 n) {
  if (n <= 0) return;
  if (n > STR_MAX) too_long(NULL);
  cy_sb_reserve(sb, n * k);
  char* p = sb->p + sb->len;
  sb->len += n * k;
  if (k == 1) memset(p, *fill, (size_t)n);
  else for (; n; n--, p += k) memcpy(p, fill, (size_t)k);
}

CY_TEXT_FN(cy_str_pad, CY_S(s), CY_V(i64, width), CY_S(fill), CY_V(int, mode), CY_V(const CyLoc*, loc)) {
  if (cy_str_len(fill) != 1) cy_raise(CY_E_TYPE, loc, "The fill character must be exactly one character long");
  i64 pad = width > 0 ? width - cy_str_len(s) : 0;
  if (pad <= 0) return s;
  i64 left = mode == 0 ? 0 : mode == 1 ? pad : pad / 2 + (pad & width & 1);
  const Txt f = OPEN(fill); /* a character: short */
  CySB sb;
  cy_sb_init(&sb);
  sb_fill(&sb, f.p, (int)f.n, left);
  cy_sb_str(&sb, s);
  sb_fill(&sb, f.p, (int)f.n, pad - left);
  KEEP_TEXT(s);
  return cy_sb_finish(&sb);
}

CY_TEXT_FN(cy_str_zfill, CY_S(s), CY_V(i64, width)) {
  i64 pad = width > 0 ? width - cy_str_len(s) : 0;
  if (pad <= 0) return s;
  const Txt t = OPEN(s);
  int sign = t.n && (t.p[0] == '+' || t.p[0] == '-');
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_lit(&sb, t.p, sign);
  sb_fill(&sb, "0", 1, pad);
  cy_sb_lit(&sb, t.p + sign, t.n - sign);
  KEEP_TEXT(s);
  return cy_sb_finish(&sb);
}

static CyListU8* list_of(const char* p, i64 n) {
  CyListU8* l = cy_alloc(sizeof(CyListU8), CY_T_LIST_U8);
  if (n) {
    char* buf = cy_alloc(sizeof(CyObj) + (size_t)n, CY_T_BUF_U8);
    l->data = (u8*)buf + sizeof(CyObj);
    memcpy(l->data, p, (size_t)n);
    CY_SET_LEN(l, n);
    CY_SET_CAP(l, cy_usable_size(buf) - sizeof(CyObj));
  }
  return l;
}
CY_FUNC_FN(CyListU8*, cy_str_encode, CY_S(s)) {
  const Txt t = OPEN(s);
  CyListU8* l = list_of(t.p, t.n);
  KEEP_TEXT(s);
  return l;
}
CyListU8* cy_sb_encode(CySB* sb) {
  CyListU8* l = list_of(sb->p, sb->len);
  KEEP(sb->p);
  return l;
}

/* Are these the bytes of the text? */
CY_FUNC_FN(bool, cy_bytes_are, CY_V(const u8*, bytes), CY_V(i64, n), CY_S(s)) {
  const Txt t = OPEN(s);
  const bool r = t.n == n && equal((const char*)bytes, t.p, n);
  KEEP_TEXT(s);
  return r;
}
/* Raises ValueError unless these n > 15 or other bytes are UTF-8; the number of continuation bytes */
static i64 valid_conts(const u8* bytes, i64 n, const CyLoc* loc) {
  i64 conts, i = valid_prefix((const char*)bytes, n, &conts);
  if (i < n) {
    int k = -check_seq(bytes + i, n - i);
    u8 c = bytes[i];
    const char* why = i + k == n && c >= 0xC2 && c <= 0xF4 ? "unexpected end of data" : c < 0xC2 || c > 0xF4 ? "invalid start byte" : "invalid continuation byte";
    if (k == 1) cy_raise(CY_E_UNICODE, loc, "'utf-8' codec can't decode byte 0x%02x in position %lld: %s", c, (long long)i, why);
    cy_raise(CY_E_UNICODE, loc, "'utf-8' codec can't decode bytes in position %lld-%lld: %s", (long long)i, (long long)(i + k - 1), why);
  }
  return conts;
}
/* last: nobody writes these bytes any more. Then a long text keeps them instead of a copy, unless they are a small part of their object. */
static inline __attribute__((always_inline)) CyS text_from_bytes(const u8* bytes, i64 n, const CyLoc* loc, bool last) {
  if (n <= 15) {
    const CyS s = n ? short_at((const char*)bytes, n) : CY_S_EMPTY;
    if (CY_LIKELY(cy_s_ascii(s))) return s;
  }
  if (last && n >= 256) {
    const size_t all = cy_slot_size(bytes); /* 0: not in the heap of this thread */
    if (all && all <= (size_t)n * 2 + 64) return CY_SL(bytes, long_word(n, valid_conts(bytes, n, loc)));
  }
  CyS r;
  if (n > 15 && n <= 512) {
    char* d = bytes_new(n);
    r = whole(d, n, fill_high(d, (const char*)bytes, n) ? valid_conts(bytes, n, loc) : 0);
  } else r = text_of((const char*)bytes, n, valid_conts(bytes, n, loc));
  KEEP(bytes);
  return r;
}
CY_TEXT_FN(cy_decode, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(const CyLoc*, loc)) { return text_from_bytes(bytes, n, loc, false); }
CY_TEXT_FN(cy_decode_last, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(const CyLoc*, loc)) { return text_from_bytes(bytes, n, loc, true); }
/* What int(b"...") and float(b"...") read, without a copy. In bytes only ASCII counts as a number. base < 0: float() */
CY_TEXT_FN(cy_number_view, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(i64, base), CY_V(const CyLoc*, loc)) {
  const char* d = (const char*)bytes;
  const CyS few = n <= 15 ? n ? short_at(d, n) : CY_S_EMPTY : CY_S_EMPTY;
  bool high = !cy_s_ascii(few);
  if (n > 15) {
    high = vhigh(vload(d + n - 16));
    for (i64 i = 0; i < n - 16; i += 16) high |= vhigh(vload(d + i));
  }
  if (CY_UNLIKELY(high)) {
    const CyListU8 b = { { 0, 0 }, (u8*)bytes, (void*)(intptr_t)n, (void*)(intptr_t)n };
    CySB sb;
    cy_sb_init(&sb);
    cy_sb_bytes(&sb, &b);
    cy_sb_lit(&sb, "", 1);
    if (base < 0) cy_raise(CY_E_VALUE, loc, "could not convert string to float: %s", sb.p);
    cy_raise(CY_E_VALUE, loc, "invalid literal for int() with base %lld: %.200s", (long long)base, sb.p);
  }
  return n <= 15 ? few : CY_SL(bytes, long_word(n, 0));
}
CY_TEXT_FN(cy_str_part, CY_S(s), CY_V(i64, a), CY_V(i64, n), CY_V(const CyLoc*, loc)) {
  const Txt t = OPEN(s);
  /* only a cut through a character can be wrong */
  if (n > 0 && (!is_lead(t.p[a]) || (a + n < t.n && !is_lead(t.p[a + n])))) return cy_decode((const u8*)t.p + a, n, loc);
  const CyS r = str_sub(s, a, n, -1);
  KEEP_TEXT(s);
  return r;
}
CY_TEXT_FN(cy_bytes_decode_lossy, CY_V(CyListU8*, b)) {
  const CyS r = cy_str_new_lossy((const char*)b->data, CY_LEN(b));
  KEEP(b);
  return r;
}

/* ------------------------------------------------------------------ string builder */

void cy_sb_reserve(CySB* sb, i64 extra) {
  if (CY_UNLIKELY(extra > STR_MAX)) too_long(NULL);
  i64 need = sb->len + extra, cap = sb->cap * 2;
  if (CY_LIKELY(need <= sb->cap)) return;
  /* a big part at once: what follows it, the end of a page for instance, is not to copy all of it again */
  if (cap < need) cap = need + (need >> 4) + 64;
  StrBuf* b;
  if (sb->p == sb->inl) {
    b = buf_new(&cap);
    memcpy(b->data, sb->inl, (size_t)sb->len);
  } else {
    if (cap > STR_MAX) too_long(NULL);
    b = cy_grow_text(buf_of(sb->p), sizeof(StrBuf) + (size_t)sb->len, sizeof(StrBuf) + (size_t)need, sizeof(StrBuf) + (size_t)cap, true); /* no text shows the buffer of a builder */
    b->cap = cap = (i64)(cy_usable_size(b) - sizeof(StrBuf));
  }
  sb->p = b->data;
  sb->cap = cap;
}

CY_TEXT_FN(cy_sb_finish, CY_V(CySB*, sb)) {
  const i64 n = sb->len;
  CyS r;
  if (n <= 15) r = cut(rd8(sb->p), rd8(sb->p + 8), n); /* there is room for more */
  else if (sb->p == sb->inl || n < sb->cap / 2) r = text_of(sb->p, n, -1);
  else { /* the buffer now belongs to the text */
    buf_of(sb->p)->used = n;
    r = CY_SL(sb->p, long_word(n, count_conts(sb->p, n)) | CY_S_ROOM);
  }
  cy_sb_init(sb);
  return r;
}

static CyS without_end(const char* p, i64 n, i64 cut) { return n > cut ? text_of(p, n - cut, -1) : CY_S_EMPTY; }
CY_TEXT_FN(cy_sb_text, CY_V(const CySB*, sb), CY_V(i64, cut)) {
  const CyS r = without_end(sb->p, sb->len, cut);
  KEEP(sb->p);
  return r;
}
void cy_pieces_add(CyListStr* l, const char* p, i64 n) {
  const i64 len = CY_LEN(l), cap = CY_CAP(l);
  if (cap - len < n) {
    CySB sb;
    if (cap) { sb.p = (char*)l->data; sb.len = len; sb.cap = cap; } else cy_sb_init(&sb);
    cy_sb_reserve(&sb, n > sb.cap ? n : sb.cap + 1); /* always a buffer of its own */
    l->data = (CyS*)(void*)sb.p;
    CY_SET_CAP(l, sb.cap);
  }
  if (n) memcpy((char*)l->data + len, p, (size_t)n);
  CY_SET_LEN(l, len + n);
}
CY_TEXT_FN(cy_pieces_text, CY_V(const CyListStr*, l), CY_V(i64, cut)) {
  const CyS r = without_end((const char*)l->data, CY_LEN(l), cut);
  KEEP(l);
  return r;
}

void cy_sb_chr_slow(CySB* sb, i64 c, const CyLoc* loc) {
  if (c < 0 || c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF)) cy_chr(c, loc); /* raises */
  sb_room(sb, 4);
  sb->len += encode((u32)c, sb->p + sb->len);
}

void cy_sb_bool(CySB* sb, bool v) { if (v) cy_sb_lit(sb, "True", 4); else cy_sb_lit(sb, "False", 5); }

void cy_sb_ptr(CySB* sb, const void* p) {
  char t[18];
  int i = 18;
  uintptr_t v = (uintptr_t)p;
  do t[--i] = "0123456789abcdef"[v & 15]; while (v >>= 4);
  t[--i] = 'x'; t[--i] = '0';
  cy_sb_lit(sb, t + i, 18 - i);
}

CY_FUNC_FN(void, cy_sb_repr, CY_V(CySB*, sb), CY_S(s)) {
  static const char hex[] = "0123456789abcdef";
  const Txt x = OPEN(s);
  const char *p = x.p, *end = p + x.n, *from = p;
  char quote = find_byte(p, x.n, '\'') && !find_byte(p, x.n, '"') ? '"' : '\'';
  cy_sb_reserve(sb, x.n + 2);
  cy_sb_lit(sb, &quote, 1);
  while (p < end) {
    u8 b = (u8)*p;
    if (b >= 32 && b < 127 && b != (u8)quote && b != '\\') { p++; continue; }
    int k, n = 0;
    u32 c = decode(p, &k);
    char t[10];
    if (c >= 160 && uc_get(c)->flags & U_PRINT) { p += k; continue; }
    t[n++] = '\\';
    if (c == (u8)quote || c == '\\') t[n++] = (char)c;
    else if (c == '\n') t[n++] = 'n';
    else if (c == '\r') t[n++] = 'r';
    else if (c == '\t') t[n++] = 't';
    else {
      int digits = c < 256 ? 2 : c < 65536 ? 4 : 8;
      t[n++] = digits == 2 ? 'x' : digits == 4 ? 'u' : 'U';
      while (digits--) t[n++] = hex[c >> 4 * digits & 15];
    }
    cy_sb_lit(sb, from, p - from);
    cy_sb_lit(sb, t, n);
    from = p += k;
  }
  cy_sb_lit(sb, from, end - from);
  cy_sb_lit(sb, &quote, 1);
  KEEP_TEXT(s);
}

void cy_sb_bytes(CySB* sb, const CyListU8* b) {
  static const char hex[] = "0123456789abcdef";
  i64 n = CY_LEN(b);
  const char *p = (const char*)b->data, *end = p + n, *from = p;
  char quote = n && find_byte(p, n, '\'') && !find_byte(p, n, '"') ? '"' : '\'';
  char head[2] = { 'b', quote };
  cy_sb_reserve(sb, n + 3);
  cy_sb_lit(sb, head, 2);
  for (; p < end; p++) {
    u8 c = (u8)*p;
    if (c >= 32 && c < 127 && c != (u8)quote && c != '\\') continue;
    char t[4] = { '\\' };
    int k = 2;
    if (c == (u8)quote || c == '\\') t[1] = (char)c;
    else if (c == '\n') t[1] = 'n';
    else if (c == '\r') t[1] = 'r';
    else if (c == '\t') t[1] = 't';
    else { t[1] = 'x'; t[2] = hex[c >> 4]; t[3] = hex[c & 15]; k = 4; }
    cy_sb_lit(sb, from, p - from);
    cy_sb_lit(sb, t, k);
    from = p + 1;
  }
  if (end > from) cy_sb_lit(sb, from, end - from); /* an empty list has no address, and memcpy must not get it */
  cy_sb_lit(sb, &quote, 1);
  KEEP(b);
}

/* ------------------------------------------------------------------ integers */

static const u64 p10[20] = { 1ull, 10ull, 100ull, 1000ull, 10000ull, 100000ull, 1000000ull, 10000000ull, 100000000ull, 1000000000ull,
  10000000000ull, 100000000000ull, 1000000000000ull, 10000000000000ull, 100000000000000ull, 1000000000000000ull, 10000000000000000ull,
  100000000000000000ull, 1000000000000000000ull, 10000000000000000000ull };

static inline int digits10(u64 v) {
  v |= 1;
  int t = (64 - __builtin_clzll(v)) * 1233 >> 12;
  return t + (v >= p10[t]);
}
/* The 8 digits of v < 10^8 as the bytes of a word, first digit lowest */
static inline u64 digits8(u32 v) {
  u64 x = v / 10000 | (u64)(v % 10000) << 32;
  u64 h = (x * 10486 >> 20) & 0x7F0000007Full, y = h | (x - h * 100) << 16;
  u64 t = (y * 103 >> 10) & 0x000F000F000F000Full;
  return t | (y - t * 10) << 8;
}
#define ASCII0 0x3030303030303030ull

/* The functions below may write up to 7 bytes past the end. put_digits writes the last n digits of v, with leading zeros. */
static inline void put_digits(char* p, u64 v, int n) {
  if (n > 16) { u64 top = v / 10000000000000000; wr8(p, (digits8((u32)(top % 100000000)) | ASCII0) >> 8 * (24 - n)); v %= 10000000000000000; p += n - 16; n = 16; }
  if (n > 8) { wr8(p, (digits8((u32)(v / 100000000 % 100000000)) | ASCII0) >> 8 * (16 - n)); p += n - 8; n = 8; }
  if (n > 0) wr8(p, (digits8((u32)(v % 100000000)) | ASCII0) >> 8 * (8 - n));
}
static inline int put_u32(char* p, u32 v) { /* v < 10^8 */
  u64 d = digits8(v);
  int zeros = __builtin_ctzll(d | 1ull << 56) & ~7; /* bits of leading zero digits */
  wr8(p, (d | ASCII0) >> zeros);
  return 8 - zeros / 8;
}
static inline int put_u64(char* p, u64 v) {
  int n = 0;
  if (v >= 100000000) {
    u64 top = v / 100000000;
    v %= 100000000;
    if (top >= 100000000) { n = put_u32(p, (u32)(top / 100000000)); top %= 100000000; wr8(p + n, digits8((u32)top) | ASCII0); n += 8; }
    else n = put_u32(p, (u32)top);
    wr8(p + n, digits8((u32)v) | ASCII0);
    return n + 8;
  }
  return put_u32(p, (u32)v);
}
static inline u64 magnitude(i64 v) { return v < 0 ? 0 - (u64)v : (u64)v; }

void cy_sb_u64(CySB* sb, u64 v) {
  sb_room(sb, 32);
  sb->len += put_u64(sb->p + sb->len, v);
}
static __attribute__((noinline)) void sb_i64_long(CySB* sb, i64 v) {
  sb_room(sb, 32);
  char* p = sb->p + sb->len;
  *p = '-';
  sb->len += (v < 0) + put_u64(p + (v < 0), magnitude(v));
}

void cy_sb_i64(CySB* sb, i64 v) {
  if (CY_UNLIKELY((u64)v >= 10000 || sb->cap - sb->len < 32)) { sb_i64_long(sb, v); return; }
  /* two times two digits next to each other, the first one in the lowest byte */
  const u32 x = (u32)v, high = x * 5243 >> 19 /* x / 100 */, two = high | (x - high * 100) << 16, tens = (two * 103 >> 10) & 0x000F000F, d = tens | (two - tens * 10) << 8;
  const int zeros = __builtin_ctz(d | 1u << 24) & ~7; /* bits of leading zero digits */
  const u32 t = (d | 0x30303030) >> zeros;
  memcpy(sb->p + sb->len, &t, 4);
  sb->len += 4 - zeros / 8;
}

CY_TEXT_FN(cy_str_num, CY_V(u64, front), CY_V(i64, n), CY_V(i64, v)) {
  if (CY_UNLIKELY((u64)v >= 100000000)) {
    char t[40], *p = t + n;
    wr8(t, front);
    *p = '-';
    p += v < 0;
    p += put_u64(p, magnitude(v));
    return text_of(t, p - t, 0);
  }
  u64 digits = digits8((u32)v);
  const int zeros = __builtin_ctzll(digits | 1ull << 56) & ~7; /* bits of leading zero digits */
  digits = (digits | ASCII0) >> zeros;
  return CY_SS(front | digits << 8 * n, digits >> 8 * (7 - n) >> 8 | CY_S_TAG(n + 8 - zeros / 8));
}

/* Digits of v in base 2, 8 or 16; returns their number (at most 64). */
static int put_base(char* p, u64 v, int shift, const char* set) {
  int n = (64 - __builtin_clzll(v | 1) + shift - 1) / shift;
  for (int i = n; i--; v >>= shift) p[i] = set[v & ((1u << shift) - 1)];
  return n;
}

CY_TEXT_FN(cy_int_base, CY_V(i64, v), CY_V(int, base)) {
  char t[67];
  int n = 0;
  if (v < 0) t[n++] = '-';
  t[n++] = '0';
  t[n++] = base == 16 ? 'x' : base == 8 ? 'o' : 'b';
  n += put_base(t + n, magnitude(v), base == 16 ? 4 : base == 8 ? 3 : 1, "0123456789abcdef");
  return text_of(t, n, 0);
}

i64 cy_ipow(i64 base, i64 exp, const CyLoc* loc) {
  if (exp < 0 && base == 0) cy_raise(CY_E_ZERODIV, loc, "0.0 cannot be raised to a negative power");
  if (exp < 0) cy_raise(CY_E_VALUE, loc, "negative exponent in an integer power (use a float base)");
  i64 r = 1;
  bool over = false; /* base no longer fits; an error only if another factor is needed */
  if (base == 0 || base == 1) return exp ? base : 1;
  if (base == -1) return exp & 1 ? -1 : 1;
  for (;; exp >>= 1) {
    if (exp & 1 && (over || __builtin_mul_overflow(r, base, &r))) cy_fail_overflow(loc);
    if (exp <= 1) return r;
    over |= __builtin_mul_overflow(base, base, &base);
  }
}

i64 cy_shl(i64 a, i64 n, const CyLoc* loc) {
  if (n < 0) cy_raise(CY_E_VALUE, loc, "negative shift count");
  if (a == 0) return 0;
  if (n > 63) cy_fail_overflow(loc);
  i64 r = (i64)((u64)a << n);
  if (r >> n != a) cy_fail_overflow(loc);
  return r;
}

CY_COLD CY_NORET void cy_bad_f2i(f64 v, const CyLoc* loc) {
  if (v != v) cy_raise(CY_E_VALUE, loc, "cannot convert float NaN to integer");
  if (v - v != 0) cy_raise(CY_E_OVERFLOW, loc, "cannot convert float infinity to integer");
  cy_fail_overflow(loc);
}
i64 cy_round_i(f64 v, const CyLoc* loc) {
  if (fabs(v) < 0x1p52) { f64 big = copysign(0x1p52, v); v = (v + big) - big; } /* the addition rounds half to even */
  return cy_f2i(v, loc);
}

/* ------------------------------------------------------------------ powers of ten and big integers */

/* tab[k + P_MIN] = floor(10^k / 2^s) where s makes the result exactly 128 bits long; exact for 0 <= k <= 55. Computed on first use
   (about 30 us) with exact arithmetic. */
#define P_MIN 342
#define P_MAX 324
typedef struct P10 { u64 hi, lo; } P10;
static const void* p10_made; /* P10[P_MIN + P_MAX + 1], see cy_table_ready() */

typedef struct Big { int n; u32 w[320]; } Big; /* little-endian, no leading zero words */

static void big_mul(Big* b, u32 m, u32 add) {
  u64 c = add;
  for (int i = 0; i < b->n; i++) { c += (u64)b->w[i] * m; b->w[i] = (u32)c; c >>= 32; }
  if (c) b->w[b->n++] = (u32)c;
}
static void big_mul_p5(Big* b, i64 k) {
  for (; k >= 13; k -= 13) big_mul(b, 1220703125, 0);
  u32 m = 1;
  while (k-- > 0) m *= 5;
  big_mul(b, m, 0);
}
static void big_shl(Big* b, i64 s) {
  int words = (int)(s / 32);
  if (!b->n) return;
  big_mul(b, 1u << s % 32, 0);
  memmove(b->w + words, b->w, (size_t)b->n * 4);
  memset(b->w, 0, (size_t)words * 4);
  b->n += words;
}
static int big_cmp(const Big* a, const Big* b) {
  if (a->n != b->n) return a->n > b->n ? 1 : -1;
  for (int i = a->n; i--;) if (a->w[i] != b->w[i]) return a->w[i] > b->w[i] ? 1 : -1;
  return 0;
}
static P10 big_top(const Big* b) {
  u32 x[5];
  for (int i = 0; i < 5; i++) x[i] = i < b->n ? b->w[b->n - 1 - i] : 0;
  int s = __builtin_clz(x[0]);
  P10 r = { (u64)x[0] << 32 | x[1], (u64)x[2] << 32 | x[3] };
  if (s) { r.hi = r.hi << s | r.lo >> (64 - s); r.lo = r.lo << s | x[4] >> (32 - s); }
  return r;
}

static CY_COLD const P10* p10_load(void) {
  const size_t size = (P_MIN + P_MAX + 1) * sizeof(P10);
  P10* tab = cy_table_room(size);
  Big b = { .n = 1, .w = { 1 } };
  for (int k = 0; k <= P_MAX; k++, big_mul(&b, 5, 0)) tab[P_MIN + k] = big_top(&b);
  b.n = 31; /* 2^960: at least 128 significant bits remain after the last division */
  memset(b.w, 0, sizeof b.w);
  b.w[30] = 1;
  for (int k = 1; k <= P_MIN; k++) {
    u64 r = 0;
    for (int i = b.n; i--;) { r = r << 32 | b.w[i]; b.w[i] = (u32)(r / 5); r %= 5; }
    while (!b.w[b.n - 1]) b.n--;
    tab[P_MIN - k] = big_top(&b);
  }
  return cy_table_ready(&p10_made, tab, size);
}
static inline P10 pow10_of(int k) {
  const P10* tab = __atomic_load_n(&p10_made, __ATOMIC_ACQUIRE);
  if (CY_UNLIKELY(!tab)) tab = p10_load();
  return tab[P_MIN + k];
}
static inline int log2_p10(int k) { return k * 1741647 >> 19; } /* floor(log2(10^k)), |k| <= 1233 */

/* ------------------------------------------------------------------ float to shortest decimal */

static inline u64 bits_of(f64 v) { u64 b; memcpy(&b, &v, 8); return b; }
static inline f64 f64_of(u64 b) { f64 v; memcpy(&v, &b, 8); return v; }
#define F64_INF 0x7FF0000000000000ull
#define F64_HIDDEN (1ull << 52)
/* |v| = *m * 2^(result) for finite v */
static inline int split_f64(u64 b, u64* m) {
  int e = (int)(b >> 52 & 2047);
  *m = (b & (F64_HIDDEN - 1)) | (e ? F64_HIDDEN : 0);
  return (e ? e : 1) - 1075;
}

/* floor(g * x / 2^128), with the lowest bit set if anything was lost */
static inline u64 mul_odd(P10 g, u64 x) {
  u128 a = (u128)g.lo * x, b = (u128)g.hi * x + (u64)(a >> 64);
  return (u64)(b >> 64) | ((u64)b > 1);
}

/* Schubfach (R. Giulietti): the decimal d * 10^*exp with the fewest digits in the rounding interval of m * 2^e, the closest one
   if there are several. narrow: m is a power of two, so the interval is shorter below. */
static u64 shortest(u64 m, int e, bool narrow, int* exp) {
  int k = (e * 1262611 - (narrow ? 524031 : 0)) >> 22; /* floor(log10(2^e)), or of 3/4 * 2^e */
  int h = e + log2_p10(-k) + 1;
  P10 g = pow10_of(-k);
  if (k > 0 || k < -55) { if (++g.lo == 0) g.hi++; } /* the method needs the ceiling */
  u64 odd = m & 1, lower = mul_odd(g, (4 * m - 2 + narrow) << h) + odd, v = mul_odd(g, 4 * m << h), upper = mul_odd(g, (4 * m + 2) << h) - odd;
  u64 s = v / 4;
  *exp = k;
  if (s >= 10) {
    u64 t = s / 10;
    bool below = lower <= 40 * t, above = 40 * t + 40 <= upper;
    if (below != above) { *exp = k + 1; return t + above; }
  }
  bool below = lower <= 4 * s, above = 4 * s + 4 <= upper;
  if (below != above) return s + above;
  return s + (v > 4 * s + 2 || (v == 4 * s + 2 && s & 1));
}

/* Drops trailing decimal zeros of d > 0; returns their number. */
static inline int strip_zeros(u64* d) {
  int n = 0;
  if (*d % 10) return 0;
  while (*d % 10000 == 0) { *d /= 10000; n += 4; }
  while (*d % 10 == 0) { *d /= 10; n++; }
  return n;
}

/* d * 10^e in the layout of repr(). Uses at most 40 bytes of p; returns the length. */
static int put_repr(char* p, u64 d, int e) {
  e += strip_zeros(&d);
  int n = digits10(d), dp = n + e; /* the point goes after digit dp */
  if (dp > 0 && dp <= 16) {
    if (n <= dp) {
      put_digits(p, d, n);
      memset(p + n, '0', 17);
      p[dp] = '.';
      return dp + 2;
    }
    put_digits(p, d, n);
    vstore(p + dp + 1, vload(p + dp));
    p[dp] = '.';
    return n + 1;
  }
  if (dp > -4 && dp <= 0) {
    memcpy(p, "0.000", 5);
    put_digits(p + 2 - dp, d, n);
    return 2 - dp + n;
  }
  put_digits(p + 1, d, n);
  p[0] = p[1];
  p[1] = '.';
  int len = n > 1 ? n + 1 : 1, x = dp - 1;
  p[len++] = 'e';
  p[len++] = x < 0 ? '-' : '+';
  if (x < 0) x = -x;
  if (x >= 100) { p[len++] = (char)('0' + x / 100); x %= 100; }
  p[len] = (char)('0' + x / 10);
  p[len + 1] = (char)('0' + x % 10);
  return len + 2;
}

/* nan, inf and integers below 2^53, common to f64 and f32; 0 = not handled. v >= 0. */
static inline int put_simple(char* p, f64 v) {
  if (v < 0x1p53) {
    u64 i = (u64)(i64)v;
    if ((f64)i != v) return 0;
    int n = put_u64(p, i);
    memcpy(p + n, ".0", 2);
    return n + 2;
  }
  if (v <= __DBL_MAX__) return 0;
  memcpy(p, v == v ? "inf" : "nan", 3);
  return 3;
}

/* repr() of a v that has at most 8 places, 0 = not handled: d / 10^8 is then rounded once from two exact numbers, and as a decimal of at most
   15 digits that converts back to v, d is the only one, hence the shortest. The digits of the fraction are the bytes of a word, so its last
   zeros are counted at once. */
static inline int put_places(char* p, f64 v) {
  if (!(v >= 1e-4 && v < 1e7)) return 0;
  u64 d = (u64)(i64)(v * 1e8 + 0.5);
  if ((f64)d / 1e8 != v) return 0;
  int n = put_u32(p, (u32)(d / 100000000));
  u64 x = digits8((u32)(d % 100000000));
  p[n] = '.';
  wr8(p + n + 1, x | ASCII0);
  return n + 9 - __builtin_clzll(x | 1) / 8;
}

void cy_sb_f64(CySB* sb, f64 v) {
  sb_room(sb, 48);
  char *start = sb->p + sb->len, *p = start;
  if (signbit(v) && v == v) { *p++ = '-'; v = -v; }
  int n = put_simple(p, v), e;
  if (!n) n = put_places(p, v);
  if (!n) {
    /* A decimal of at most 15 digits that converts back to v is the only one, hence the shortest. Below 1e7 put_places has tried 8 places. */
    u64 d = v < 1e9 && v >= 1e7 ? (u64)(i64)(v * 1e6 + 0.5) : 0;
    if (d && (f64)d / 1e6 == v) n = put_repr(p, d, -6);
    else {
      u64 b = bits_of(v), m;
      e = split_f64(b, &m);
      d = shortest(m, e, m == F64_HIDDEN && e > -1074, &e);
      n = put_repr(p, d, e);
    }
  }
  sb->len += p - start + n;
}

void cy_sb_f32(CySB* sb, f32 v) {
  sb_room(sb, 48);
  char *start = sb->p + sb->len, *p = start;
  if (signbit(v) && v == v) { *p++ = '-'; v = -v; }
  int n = v < 0x1p24f || !(v <= __FLT_MAX__) ? put_simple(p, v) : 0;
  if (!n) {
    u32 b;
    memcpy(&b, &v, 4);
    int e = (int)(b >> 23);
    u64 m = (b & 0x7FFFFF) | (e ? 0x800000 : 0);
    e = (e ? e : 1) - 150;
    u64 d = shortest(m, e, m == 0x800000 && e > -149, &e);
    n = put_repr(p, d, e);
  }
  sb->len += p - start + n;
}

/* ------------------------------------------------------------------ decimal to float */

/* Correctly rounded w * 10^q as the bits of a double. Returns false when 128 bits of 10^q do not decide the rounding; *out is then the
   smaller candidate. The product of w and the truncated power is a lower bound, off by less than one unit of w. */
static bool scale10(u64 w, i64 q, u64* out) {
  *out = 0;
  if (w == 0 || q < -342) return true;
  *out = F64_INF;
  if (q > 308) return true;
  int lz = __builtin_clzll(w);
  w <<= lz;
  P10 t = pow10_of((int)q);
  u128 lo = (u128)w * t.lo, top = (u128)w * t.hi + (u64)(lo >> 64);
  u64 low = (u64)lo;
  int msb = (int)(top >> 127), e = log2_p10((int)q) + 63 - lz + msb; /* the value is in [2^e, 2^(e+1)) */
  if (!msb) { top = top << 1 | low >> 63; low <<= 1; }
  if (e > 1023) return true;
  int keep = e >= -1022 ? 53 : e + 1075; /* bits of the result */
  if (keep <= 0) { *out = keep == 0; return true; }
  int drop = 128 - keep;
  u64 m = (u64)(top >> drop);
  u128 half = (u128)1 << (drop - 1), rem = top & (half * 2 - 1);
  bool exact = q >= 0 && q <= 55, up = rem > half || (rem == half && (!exact || low || m & 1));
  *out = (e >= -1022 ? (u64)(e + 1022) << 52 : 0) + m + up;
  return exact || up || half - rem > 2;
}

/* The digits of p[0..end) (a point and underscores are skipped) times 10^x, given the smaller of the two candidate results */
static CY_COLD u64 decide(const char* p, const char* end, i64 x, u64 cand) {
  Big a = { .n = 0 }, b = { .n = 0 };
  int digits = 0;
  bool dot = false, sticky = false;
  for (; p < end; p++) {
    if (*p == '.') dot = true;
    if ((u8)(*p - '0') > 9) continue;
    if (digits < 800) { big_mul(&a, 10, (u32)(*p - '0')); digits += a.n > 0; x -= dot; }
    else { sticky |= *p != '0'; x += !dot; }
  }
  if (sticky) { big_mul(&a, 10, 1); x--; } /* no midpoint has that many digits */
  u64 m;
  int e = split_f64(cand, &m) - 1; /* the midpoint is (2m + 1) * 2^e */
  big_mul(&b, 0, (u32)(2 * m + 1));
  if (m >> 31) b.w[b.n++] = (u32)(m >> 31);
  if (x >= 0) big_mul_p5(&a, x); else big_mul_p5(&b, -x);
  if (x > e) big_shl(&a, x - e); else big_shl(&b, e - x);
  int c = big_cmp(&a, &b);
  return cand + (c > 0 || (c == 0 && m & 1));
}

static inline bool eight_digits(u64 x) {
  return (((x + 0x4646464646464646ull) | (x - 0x3030303030303030ull)) & 0x8080808080808080ull) == 0;
}
static inline u32 eight_value(u64 x) {
  x = (x & 0x0F0F0F0F0F0F0F0Full) * 2561 >> 8;
  x = (x & 0x00FF00FF00FF00FFull) * 6553601 >> 16;
  return (u32)((x & 0x0000FFFF0000FFFFull) * 42949672960001ull >> 32);
}

/* The k < 8 characters in front of `end` as a number of eight digits, with zeros in front. There are at least 8 bytes in front of `end`. */
static inline u64 last_digits(const char* end, i64 k) {
  const u64 zeros = 0x3030303030303030ull;
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  return (rd8(end - 8) >> 8 * (8 - k) << 8 * (8 - k)) | zeros >> 8 * k;
#else
  char t[8];
  memcpy(t, &zeros, 8); memcpy(t + 8 - k, end - k, (size_t)k);
  return rd8(t);
#endif
}

/* Unsigned decimal float syntax with Python's underscore rule; false if malformed */
static bool parse_dec(const char* p, const char* end, f64* out) {
  const char* start = p;
  u64 w = 0;
  i64 q = 0;
  int n = 0; /* significant digits in w */
  bool any = false, dot = false, cut = false;
  for (; p < end; p++) {
    u32 c = (u8)*p - '0';
    if (c < 10) {
      any = true;
      if (n && n <= 11 && end - p >= 8 && eight_digits(rd8(p))) {
        w = w * 100000000 + eight_value(rd8(p));
        n += 8; p += 7;
        if (dot) q -= 8;
      } else if (n && end - p < 8 && end - start >= 8 && n + (end - p) <= 19 && eight_digits(last_digits(end, end - p))) {
        /* nothing but digits up to the end: one step instead of a loop whose length nobody can guess */
        static const u32 pw[8] = { 1, 10, 100, 1000, 10000, 100000, 1000000, 10000000 };
        const int k = (int)(end - p);
        w = w * pw[k] + eight_value(last_digits(end, k));
        n += k; p = end;
        if (dot) q -= k;
        break;
      } else if (n < 19) { w = w * 10 + c; n += w != 0; q -= dot; }
      else { cut |= c != 0; q += !dot; }
    } else if (*p == '.' && !dot) dot = true;
    else if (*p == '_' && p > start && (u8)(p[-1] - '0') < 10 && end - p > 1 && (u8)(p[1] - '0') < 10) continue;
    else break;
  }
  if (!any) return false;
  const char* mant_end = p;
  i64 x = 0;
  if (p < end) {
    if ((*p | 32) != 'e' || ++p == end) return false;
    bool neg = *p == '-';
    if (neg || *p == '+') p++;
    if (p == end || (u8)(*p - '0') > 9) return false;
    for (; p < end; p++) {
      if ((u8)(*p - '0') < 10) { if (x < 1000000000000000) x = x * 10 + (*p - '0'); }
      else if (*p != '_' || (u8)(p[-1] - '0') > 9 || end - p < 2 || (u8)(p[1] - '0') > 9) return false;
    }
    if (neg) x = -x;
  }
  q += x;
  if (!cut && w < 1ull << 53 && q >= -22 && q <= 22) { /* both factors are exact, so one rounding (Clinger) */
    static const f64 pf[23] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22 };
    *out = q < 0 ? (f64)w / pf[-q] : (f64)w * pf[q];
    return true;
  }
  u64 b, b2;
  bool sure = scale10(w, q, &b);
  if (cut) sure = sure && scale10(w + 1, q, &b2) && b2 == b;
  *out = f64_of(sure ? b : decide(start, mant_end, x, b));
  return true;
}

bool cy_dec_f64(const char* p, const char* end, f64* out) { return parse_dec(p, end, out); }
bool cy_dec_scaled(u64 w, i64 q, f64* out) {
  if (w < 1ull << 53 && q >= -22 && q <= 22) { /* both factors are exact, so one rounding */
    static const f64 pf[23] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22 };
    *out = q < 0 ? (f64)w / pf[-q] : (f64)w * pf[q];
    return true;
  }
  u64 b;
  if (!scale10(w, q, &b)) return false;
  *out = f64_of(b);
  return true;
}

f64 cy_scaled(u64 w, bool neg, i64 q) {
  f64 v;
  if (w >= 10000000000000000000ull || !cy_dec_scaled(w, q, &v)) { /* the digits have to decide */
    char t[48];
    int n = put_u64(t, w);
    t[n++] = 'e';
    if (q < 0) t[n++] = '-';
    n += put_u64(t + n, q < 0 ? 0 - (u64)q : (u64)q);
    parse_dec(t, t + n, &v);
  }
  return neg ? -v : v;
}

/* ------------------------------------------------------------------ int() and float() */

static CY_COLD CY_NORET void bad_literal(CyExcKind kind, const char* what, i64 base, CyS s, const CyLoc* loc) {
  CySB sb;
  cy_sb_init(&sb);
  cy_sb_lit(&sb, what, (i64)strlen(what));
  if (base >= 0) {
    cy_sb_i64(&sb, base);
    cy_sb_lit(&sb, ": ", 2);
  }
  i64 at = sb.len;
  cy_sb_repr(&sb, s);
  if (base >= 0 && count_chars(sb.p + at, sb.len - at) > 200) sb.len = at + skip_fwd(sb.p + at, 0, 200, sb.len - at); /* like Python */
  cy_sb_lit(&sb, "", 1);
  cy_raise(kind, loc, "%s", sb.p);
}

/* The text of a number without surrounding white space. Other scripts' digits and spaces become ASCII, as in Python. */
static void number_text(Txt s, bool ascii, CySB* sb, const char** from, const char** to) {
  const char *p = s.p, *end = p + s.n;
  if (!ascii) {
    cy_sb_init(sb);
    for (int k; p < end; p += k) {
      u32 c = decode(p, &k);
      if (c >= 128) {
        u32 f = uc_get(c)->flags;
        /* a run of decimal digits starts at a zero and consists of whole groups of ten */
        c = f & U_DECIMAL ? '0' + (c - (uc_tables()->run[uc_find(uc_tables(), c)] >> 8)) % 10 : f & U_SPACE ? ' ' : '?';
      }
      cy_sb_reserve(sb, 1);
      sb->p[sb->len++] = (char)c;
    }
    p = sb->p; end = p + sb->len;
  }
  while (p < end && (*p == ' ' || (u8)(*p - 9) < 5)) p++;
  while (p < end && (end[-1] == ' ' || (u8)(end[-1] - 9) < 5)) end--;
  *from = p; *to = end;
}

CY_FUNC_FN(i64, cy_parse_int, CY_S(s), CY_V(i64, base), CY_V(const CyLoc*, loc)) {
  static const char bad[] = "invalid literal for int() with base ";
  if (base == 10 && cy_s_short(s)) { /* at most 15 plain digits, nearly always */
    const bool minus = (u8)s.a == '-';
    const i64 n = (i64)(s.b >> 56 & 15) - minus;
    u128 w = ((u128)(s.b & LOW56) << 64 | s.a) >> 8 * minus;
    if (CY_LIKELY(n > 0)) { /* the digits in front of a full number of 16 */
      w = w << 8 * (16 - n) | ((u128)ASCII0 << 64 | ASCII0) >> 8 * n;
      const u64 hi = (u64)w, lo = (u64)(w >> 64);
      if (CY_LIKELY(eight_digits(lo) && (n <= 8 || eight_digits(hi)))) {
        const i64 v = (n <= 8 ? 0 : (i64)eight_value(hi) * 100000000) + eight_value(lo);
        return minus ? -v : v;
      }
    }
  }
  if (base != 0 && (base < 2 || base > 36)) cy_raise(CY_E_VALUE, loc, "int() base must be >= 2 and <= 36, or 0");
  const Txt t = OPEN(s);
  CySB sb;
  const char *p, *end;
  number_text(t, cy_s_ascii(s), &sb, &p, &end);
  bool neg = p < end && *p == '-', over = false, zero_only = false;
  if (neg || (p < end && *p == '+')) p++;
  i64 b = base;
  if (end - p >= 2 && *p == '0') {
    char c = p[1] | 32;
    int prefix = c == 'x' ? 16 : c == 'o' ? 8 : c == 'b' ? 2 : 0;
    if (prefix && (b == 0 || b == prefix)) { b = prefix; p += 2; if (p < end && *p == '_') p++; }
    else zero_only = b == 0;
  }
  if (b == 0) b = 10;
  u64 v = 0;
  const char* q = p;
  for (; b == 10 && end - q >= 8 && v < 10000000000 && eight_digits(rd8(q)); q += 8) v = v * 100000000 + eight_value(rd8(q));
  for (; q < end; q++) {
    u32 c = (u8)*q, d = c - '0' < 10 ? c - '0' : (c | 32) - 'a' < 26 ? (c | 32) - 'a' + 10 : 99;
    if (d >= (u64)b) {
      if (c == '_' && q > p && q[-1] != '_' && end - q > 1) continue;
      break;
    }
    if (CY_LIKELY(v < 1ull << 58)) v = v * (u64)b + d;
    else over |= __builtin_mul_overflow(v, (u64)b, &v) || __builtin_add_overflow(v, d, &v);
  }
  KEEP_TEXT(s);
  if (p == end || q < end || (zero_only && (v || over))) bad_literal(CY_E_VALUE, bad, base, s, loc);
  if (over || v > (u64)INT64_MAX + neg) bad_literal(CY_E_OVERFLOW, "int() result does not fit in 64 bits: ", -1, s, loc);
  return neg ? (i64)(0 - v) : (i64)v;
}

static bool is_word(const char* p, const char* end, const char* word) {
  while (p < end && *word && (*p | 32) == *word) p++, word++;
  return p == end && !*word;
}

/* The usual number: a short text of digits with at most one point among them and perhaps a minus. false: read it with care */
static inline bool short_float(CyS s, f64* out) {
  static const f64 pf[16] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15 };
  const u64 dots = ASCII0 - 0x0202020202020202ull, ones = 0x0101010101010101ull, tops = 0x8080808080808080ull;
  /* white space, a plus, an exponent, any letter: away before the work, so that the careful way costs what it did */
  const V all = (V)(V2){ s.a, s.b & LOW56 };
  if (lanes(((V)(all < (i8)'-') & (V)(all != (i8)0)) | (V)(all > (i8)'9'))) return false;
  const bool minus = (u8)s.a == '-';
  i64 n = (i64)(s.b >> 56 & 15) - minus;
  {
    /* The point is mostly among the first 8 characters: then two words do it. What the test above has let through is a digit exactly if it has
       this bit: the others are '-', '.', '/' and the byte 0. */
    const u64 digit = 0x1010101010101010ull, up = s.b & LOW56, lo = minus ? s.a >> 8 | up << 56 : s.a, hi = minus ? up >> 8 : up;
    const u64 x = lo ^ dots, at = (x - ones) & ~x & tops;
    if (CY_LIKELY(at != 0)) {
      const u64 front = (at ^ (at - 1)) >> 8, some = (lo & front) | (lo >> 8 & ~front) | hi << 56, more = hi >> 8; /* without the point */
      const i64 whole = __builtin_ctzll(at) >> 3; /* so many digits are in front of it */
      i64 v;
      n--;
      if (n >= 8) {
        static const i64 pi[8] = { 1, 10, 100, 1000, 10000, 100000, 1000000, 10000000 };
        const int k = (int)n - 8; /* 0 to 6 digits are in the second word */
        const u64 y = more << 8 << (56 - 8 * k) | ASCII0 >> 8 * k;
        if ((some & y & digit) != digit) return false;
        v = (i64)eight_value(some) * pi[k] + eight_value(y);
      } else {
        if (n <= 0) return false;
        const u64 y = some << (64 - 8 * n) | ASCII0 >> 8 * n;
        if ((y & digit) != digit) return false;
        v = eight_value(y);
      }
      const f64 r = (f64)v / pf[n - whole]; /* both are exact, so one rounding, as in parse_dec */
      *out = minus ? -r : r;
      return true;
    }
  }
  u128 w = ((u128)(s.b & LOW56) << 64 | s.a) >> 8 * minus;
  /* the first point: the lowest byte that this marks is right, and behind the text there are zeros */
  const u64 xl = (u64)w ^ dots, xh = (u64)(w >> 64) ^ dots, ml = (xl - ones) & ~xl & tops, mh = (xh - ones) & ~xh & tops;
  i64 frac = 0;
  if (ml | mh) { /* take it out */
    const int at = ml ? __builtin_ctzll(ml) >> 3 : 8 + (__builtin_ctzll(mh) >> 3);
    const u128 front = ((u128)1 << 8 * at) - 1;
    w = (w & front) | (w >> 8 & ~front);
    n--;
    frac = n - at;
  }
  if (n <= 0) return false;
  w = w << 8 * (16 - n) | ((u128)ASCII0 << 64 | ASCII0) >> 8 * n; /* zeros in front, 16 digits together */
  const u64 hi = (u64)w, lo = (u64)(w >> 64);
  if (!(eight_digits(hi) && eight_digits(lo))) return false;
  const f64 v = (f64)((i64)eight_value(hi) * 100000000 + eight_value(lo)) / pf[frac]; /* both are exact, so one rounding, as in parse_dec */
  *out = minus ? -v : v;
  return true;
}

/* Every other number. A function of its own: its room on the stack is not for the usual ones */
static __attribute__((noinline)) f64 any_float(CyS s, const CyLoc* loc) {
  const Txt t = OPEN(s);
  CySB sb;
  const char *p, *end;
  f64 v;
  number_text(t, cy_s_ascii(s), &sb, &p, &end);
  bool neg = p < end && *p == '-';
  if (neg || (p < end && *p == '+')) p++;
  if (!parse_dec(p, end, &v)) {
    if (is_word(p, end, "inf") || is_word(p, end, "infinity")) v = INFINITY;
    else if (is_word(p, end, "nan")) v = NAN;
    else bad_literal(CY_E_VALUE, "could not convert string to float: ", -1, s, loc);
  }
  KEEP_TEXT(s);
  return neg ? -v : v;
}
CY_FUNC_FN(f64, cy_parse_float, CY_S(s), CY_V(const CyLoc*, loc)) {
  f64 few;
  if (cy_s_short(s) && CY_LIKELY(short_float(s, &few))) return few;
  return any_float(s, loc);
}

/* ------------------------------------------------------------------ exact decimal expansion */

typedef struct Digits { int n, dp; char d[808]; } Digits; /* 0.d1d2...dn * 10^dp, no trailing zeros; zero has n = 0, dp = 1 */

static void exact_digits(u64 b, Digits* r) {
  u64 m;
  int e = split_f64(b, &m), n = 0, frac = 0;
  r->n = 0; r->dp = 1;
  if (!m) return;
  int tz = __builtin_ctzll(m);
  m >>= tz; e += tz;
  u32 a[90]; /* base 10^9, little-endian */
  for (; m; m /= 1000000000) a[n++] = (u32)(m % 1000000000);
  if (e < 0) frac = -e; /* m / 2^f = m * 5^f / 10^f */
  for (int left = frac ? frac : e; left > 0;) {
    int step = e < 0 ? (left < 13 ? left : 13) : left < 29 ? left : 29;
    u32 f = 1u << step;
    if (e < 0) { f = 1; for (int i = 0; i < step; i++) f *= 5; }
    u64 c = 0;
    for (int i = 0; i < n; i++) { c += (u64)a[i] * f; a[i] = (u32)(c % 1000000000); c /= 1000000000; }
    for (; c; c /= 1000000000) a[n++] = (u32)(c % 1000000000);
    left -= step;
  }
  int k = put_u64(r->d, a[n - 1]);
  for (int i = n - 1; i--; k += 9) put_digits(r->d + k, a[i], 9);
  r->dp = k - frac;
  while (r->d[k - 1] == '0') k--;
  r->n = k;
}

/* Keeps the first `keep` digits, rounding half to even. */
static void round_digits(Digits* r, i64 keep) {
  if (keep >= r->n) return;
  bool up = false;
  int k = keep < 0 ? 0 : (int)keep;
  if (keep >= 0) up = r->d[k] > '5' || (r->d[k] == '5' && (k + 1 < r->n || (k > 0 && r->d[k - 1] & 1)));
  if (up) {
    while (k > 0 && r->d[k - 1] == '9') k--;
    if (k > 0) r->d[k - 1]++;
    else { r->d[k++] = '1'; r->dp++; }
  } else while (k > 0 && r->d[k - 1] == '0') k--;
  r->n = k;
  if (!k) r->dp = 1;
}

/* The first `keep` digits of v > 0, correctly rounded, half to even. */
static void leading_digits(u64 b, i64 keep, Digits* r) {
  u64 m;
  int e = split_f64(b, &m);
  if (keep <= 17 && m) {
    int lz = __builtin_clzll(m), n = (int)keep;
    m <<= lz; e -= lz;
    int x = (e + 63) * 1262611 >> 22; /* floor(log10(v)), perhaps one less */
    for (int k = n - 1 - x; k <= P_MAX && k >= -P_MIN; k--, x++) {
      P10 t = pow10_of(k);
      u128 lo = (u128)m * t.lo, top = (u128)m * t.hi + (u64)(lo >> 64);
      int drop = 63 - e - log2_p10(k); /* v * 10^k = top / 2^drop, 64 < drop < 128; top is less than 2 too small */
      u64 q = (u64)(top >> drop);
      if (q >= p10[n]) continue;
      u128 half = (u128)1 << (drop - 1), rem = top & (half * 2 - 1);
      bool exact = k >= 0 && k <= 55;
      if (!exact && rem < half && half - rem <= 2) break;
      q += rem > half || (rem == half && (!exact || (u64)lo || q & 1));
      if (q == p10[n]) { q /= 10; x++; }
      r->dp = x + 1;
      strip_zeros(&q);
      r->n = put_u64(r->d, q);
      return;
    }
  }
  exact_digits(b, r);
  round_digits(r, keep);
}

/* |v| < 2^63 with prec <= 19 digits after the point, in 128-bit arithmetic: *whole and *frac (prec digits), rounded half to even */
static inline bool fixed_small(u64 b, int prec, u64* whole, u64* frac) {
  u64 m;
  int k = -split_f64(b, &m);
  *frac = 0;
  if (k <= 0) { if (k >= -10) *whole = m << -k; return k >= -10; }
  *whole = k < 64 ? m >> k : 0;
  if (k < 64) m &= (1ull << k) - 1;
  if (k > 127) return true; /* m * 10^19 < 2^117 */
  u128 x = (u128)m * p10[prec], half = (u128)1 << (k - 1), rem = x & (half * 2 - 1);
  u64 q = (u64)(x >> k);
  q += rem > half || (rem == half && (prec ? q : *whole) & 1);
  if (q == p10[prec]) { q = 0; ++*whole; }
  *frac = q;
  return true;
}

f64 cy_round_n(f64 v, i64 digits) {
  u64 b = bits_of(v), sign = b & 1ull << 63, whole, frac, r;
  b ^= sign;
  if (b >= F64_INF || digits > 323 || b == 0) return v;
  if (digits < -308) return f64_of(sign);
  if (digits >= 0 && v >= -0x1p52 && v <= 0x1p52) {
    if (digits <= 19 && fixed_small(b, (int)digits, &whole, &frac)) {
      u64 all;
      if (!__builtin_mul_overflow(whole, p10[digits], &all) && !__builtin_add_overflow(all, frac, &all)) {
        if (all < 1ull << 53) return f64_of(bits_of((f64)all / (f64)p10[digits]) | sign);
        if (scale10(all, -digits, &r)) return f64_of(r | sign);
      }
    }
  } else if (digits >= 0) return v; /* an integer */
  Digits d;
  char t[840];
  exact_digits(b, &d);
  round_digits(&d, d.dp + digits);
  if (!d.n) return f64_of(sign);
  memcpy(t, d.d, (size_t)d.n);
  int n = d.n, x = d.dp - d.n;
  t[n++] = 'e';
  t[n++] = x < 0 ? '-' : '+';
  n += put_u64(t + n, (u64)(x < 0 ? -x : x));
  parse_dec(t, t + n, &v);
  if (v > __DBL_MAX__) cy_raise(CY_E_OVERFLOW, NULL, "rounded value too large to represent");
  return f64_of(bits_of(v) | sign);
}

/* ------------------------------------------------------------------ format specs */

typedef struct Spec {
  i64 width, prec;       /* -1 = not given */
  char fill[4]; int nfill;
  char align, sign;      /* 0 = not given (align then has the default of the type) */
  bool alt, no_neg_zero;
  const char* object;    /* the name of the type of the value, for errors */
  char group;            /* 0, ',' or '_' */
  u32 type;              /* 0 = not given */
} Spec;

static CY_COLD CY_NORET void bad_spec(const CyLoc* loc, const char* msg) { cy_raise(CY_E_VALUE, loc, "%s", msg); }

static CY_COLD CY_NORET void bad_type(const CyLoc* loc, u32 type, const char* object) {
  if (type > 32 && type < 128) cy_raise(CY_E_VALUE, loc, "Unknown format code '%c' for object of type '%s'", (char)type, object);
  cy_raise(CY_E_VALUE, loc, "Unknown format code '\\x%x' for object of type '%s'", type, object);
}

static const char* spec_int(const char* p, const char* end, i64* out, const CyLoc* loc) {
  const char* from = p;
  i64 v = 0;
  for (; p < end && (u8)(*p - '0') < 10; p++)
    if (__builtin_mul_overflow(v, 10, &v) || __builtin_add_overflow(v, *p - '0', &v)) bad_spec(loc, "Too many decimal digits in format string");
  if (p > from) *out = v;
  return p;
}

/* [[fill]align][sign][z][#][0][width][,_][.precision][type] */
static void parse_spec(CyS spec, Spec* f, char align, char type, const char* object, const CyLoc* loc) {
  const Txt t = OPEN(spec);
  const char *p = t.p, *end = p + t.n;
  int k;
  *f = (Spec){ .width = -1, .prec = -1, .fill = " ", .nfill = 1, .align = align, .object = object };
#define IS_ALIGN(c) ((c) == '<' || (c) == '>' || (c) == '=' || (c) == '^')
  bool filled = false, aligned = false;
  if (p < end) {
    decode(p, &k);
    if (p + k < end && IS_ALIGN(p[k])) { memcpy(f->fill, p, (size_t)k); f->nfill = k; f->align = p[k]; p += k + 1; filled = aligned = true; }
    else if (IS_ALIGN(*p)) { f->align = *p++; aligned = true; }
  }
  if (p < end && (*p == '+' || *p == '-' || *p == ' ')) f->sign = *p++;
  if (p < end && *p == 'z') { f->no_neg_zero = true; p++; }
  if (p < end && *p == '#') { f->alt = true; p++; }
  if (!filled && p < end && *p == '0') {
    f->fill[0] = '0';
    if (!aligned && align == '>') f->align = '=';
    p++;
  }
  p = spec_int(p, end, &f->width, loc);
  if (f->width > STR_MAX) f->width = STR_MAX + 1; /* fails later, without overflow */
  if (p < end && *p == ',') { f->group = ','; p++; }
  if (p < end && *p == '_') {
    if (f->group) bad_spec(loc, "Cannot specify both ',' and '_'.");
    f->group = '_';
    p++;
  }
  if (p < end && *p == ',' && f->group == '_') bad_spec(loc, "Cannot specify both ',' and '_'.");
  if (p < end && *p == '.') {
    p = spec_int(p + 1, end, &f->prec, loc);
    if (f->prec < 0) bad_spec(loc, "Format specifier missing precision");
  }
  f->type = (u8)type;
  if (p < end) {
    f->type = decode(p, &k);
    if (p + k < end)
      cy_raise(CY_E_VALUE, loc, "Invalid format specifier '%.*s' for object of type '%s'", (int)(t.n < 1000 ? t.n : 1000), t.p, object);
  }
  if (f->group) {
    static const char any[] = "deEfFgG%", four[] = "boxX";
    u32 c = f->type;
    if (c == 0 || (c < 128 && (strchr(any, (int)c) || (f->group == '_' && strchr(four, (int)c))))) return;
    if (c > 32 && c < 128) cy_raise(CY_E_VALUE, loc, "Cannot specify '%c' with '%c'.", f->group, (char)c);
    cy_raise(CY_E_VALUE, loc, "Cannot specify '%c' with '\\x%x'.", f->group, c);
  }
}

/* Writes prefix (sign, 0x) and body; the first `whole` characters of body are grouped digits. */
static void put_number(CySB* sb, const Spec* f, const char* prefix, i64 nprefix, const char* body, i64 whole, i64 nbody) {
  if (f->width <= nprefix + nbody && !f->group) { /* nothing to pad, the usual case */
    cy_sb_lit(sb, prefix, nprefix);
    cy_sb_lit(sb, body, nbody);
    return;
  }
  i64 rest = nbody - whole, digits = whole, seps = 0, per = f->type == 'x' || f->type == 'X' || f->type == 'o' || f->type == 'b' ? 4 : 3;
  if (f->group && whole) {
    if (f->align == '=' && f->fill[0] == '0' && f->nfill == 1) { /* zero padding takes part in the grouping */
      i64 room = f->width - nprefix - rest, d = room / (per + 1) * per + (room % (per + 1) ? room % (per + 1) : 1);
      if (room > 0 && d > digits) digits = d;
    }
    if (digits > STR_MAX) too_long(NULL);
    seps = (digits - 1) / per;
  }
  i64 pad = f->width - nprefix - digits - seps - rest;
  if (pad < 0) pad = 0;
  i64 left = f->align == '>' ? pad : f->align == '^' ? pad / 2 : 0, mid = f->align == '=' ? pad : 0;
  sb_fill(sb, f->fill, f->nfill, left);
  cy_sb_lit(sb, prefix, nprefix);
  sb_fill(sb, f->fill, f->nfill, mid);
  if (digits > whole) { /* rare: zeros and digits are grouped together */
    CySB t;
    cy_sb_init(&t);
    sb_fill(&t, "0", 1, digits - whole);
    cy_sb_lit(&t, body, nbody);
    Spec g = *f;
    g.width = -1;
    put_number(sb, &g, "", 0, t.p, digits, digits + rest);
  } else {
    cy_sb_reserve(sb, digits + seps + rest);
    char* p = sb->p + sb->len;
    i64 i = digits - seps * per;
    copy(p, body, i);
    for (p += i; i < digits; i += per, p += per) { *p++ = f->group; copy(p, body + i, per); }
    copy(p, body + digits, rest);
    sb->len += digits + seps + rest;
  }
  sb_fill(sb, f->fill, f->nfill, pad - left - mid);
}

static void fmt_float(CySB* sb, f64 v, const Spec* f, const char* object, const CyLoc* loc) {
  u32 type = f->type;
  char low = (char)(type | 32);
  if (type && !(type < 128 && strchr("eEfFgGn%", (int)type))) bad_type(loc, type, object);
  if (f->prec > INT32_MAX) bad_spec(loc, "precision too big");
  if (type == '%') v *= 100;
  bool upper = type == 'E' || type == 'F' || type == 'G', repr = type == 0;
  u64 b = bits_of(v) & ~(1ull << 63);
  bool neg = signbit(v) && v == v;
  i64 prec = f->prec >= 0 ? f->prec : 6, whole = 0;
  CySB t;
  cy_sb_init(&t);
  if (b >= F64_INF) cy_sb_lit(&t, b > F64_INF ? (upper ? "NAN" : "nan") : upper ? "INF" : "inf", 3);
  else if (low == 'f' || type == '%') {
    u64 w, q;
    if (prec <= 19 && fixed_small(b, (int)prec, &w, &q)) {
      if (f->no_neg_zero && !(w | q)) neg = false;
      whole = put_u64(t.p, w);
      t.p[whole] = '.';
      put_digits(t.p + whole + 1, q, (int)prec);
      t.len = whole + (prec || f->alt) + prec;
    } else {
      Digits d;
      exact_digits(b, &d);
      round_digits(&d, d.dp + prec);
      if (f->no_neg_zero && !d.n) neg = false;
      whole = d.dp > 0 && d.n ? d.dp : 1;
      i64 lead = !d.n ? prec : d.dp < 0 ? -d.dp : 0, at = d.dp > 0 && d.n ? (d.n < d.dp ? d.n : d.dp) : 0; /* zeros after the point; digits before it */
      cy_sb_lit(&t, d.d, at);
      sb_fill(&t, "0", 1, whole - at);
      if (prec || f->alt) cy_sb_lit(&t, ".", 1);
      if (d.n) {
        sb_fill(&t, "0", 1, lead);
        cy_sb_lit(&t, d.d + at, d.n - at);
        lead += d.n - at;
      } else sb_fill(&t, "0", 1, prec);
      sb_fill(&t, "0", 1, prec - lead);
    }
  } else {
    Digits d = { .n = 0, .dp = 1 };
    bool exp = low == 'e';
    if (repr && f->prec < 0) {
      u64 m;
      int e = split_f64(b, &m);
      if (m) {
        u64 s = shortest(m, e, m == F64_HIDDEN && e > -1074, &e);
        e += strip_zeros(&s);
        d.n = put_u64(d.d, s);
        d.dp = d.n + e;
      }
      exp = d.dp <= -4 || d.dp > 16;
      prec = d.n;
    } else {
      if (exp) prec++;
      else if (prec == 0) prec = 1;
      leading_digits(b, prec, &d);
      if (!exp) {
        exp = d.dp <= -4 || d.dp > prec - repr;
        if (!f->alt) prec = d.n;
      }
    }
    if (f->no_neg_zero && !d.n) neg = false;
    /* prec = number of digits to show, d.n of them real */
    if (prec < 1) prec = 1;
    if (exp) {
      if (d.n) cy_sb_lit(&t, d.d, 1); else cy_sb_lit(&t, "0", 1);
      whole = 1;
      if (prec > 1 || f->alt) cy_sb_lit(&t, ".", 1);
      if (d.n > 1) cy_sb_lit(&t, d.d + 1, d.n - 1);
      sb_fill(&t, "0", 1, prec - (d.n > 1 ? d.n : 1));
      int x = d.dp - 1, ax = x < 0 ? -x : x;
      char e[16] = { upper ? 'E' : 'e', x < 0 ? '-' : '+' };
      int n = 2 + (ax < 100 ? 2 : 3);
      put_digits(e + 2, (u64)ax, n - 2);
      cy_sb_lit(&t, e, n);
    } else {
      whole = d.dp > 0 ? d.dp : 1;
      i64 at = d.dp <= 0 ? 0 : d.n < d.dp ? d.n : d.dp, places = prec - d.dp;
      cy_sb_lit(&t, d.d, at);
      sb_fill(&t, "0", 1, whole - at);
      if (repr && places < 1) places = 1;
      if (places > 0 || f->alt) cy_sb_lit(&t, ".", 1);
      if (d.dp < 0) { sb_fill(&t, "0", 1, -d.dp); places += d.dp; }
      cy_sb_lit(&t, d.d + at, d.n - at);
      sb_fill(&t, "0", 1, places - (d.n - at));
    }
  }
  if (type == '%') cy_sb_lit(&t, "%", 1);
  char sign = neg ? '-' : f->sign == '-' ? 0 : f->sign;
  put_number(sb, f, &sign, sign != 0, t.p, whole, t.len);
}

static void fmt_int(CySB* sb, u64 v, bool neg, const Spec* f, const CyLoc* loc) {
  char prefix[3] = "", body[72];
  int np = 0, n = 0;
  u32 type = f->type;
  if (type && strchr("eEfFgG%", (int)(type < 128 ? type : 1))) { fmt_float(sb, neg ? -(f64)v : (f64)v, f, "int", loc); return; }
  if (type && !strchr("bcdoxXn", (int)(type < 128 ? type : 1))) bad_type(loc, type, f->object);
  if (f->prec >= 0) bad_spec(loc, "Precision not allowed in integer format specifier");
  if (f->no_neg_zero) bad_spec(loc, "Negative zero coercion (z) not allowed in integer format specifier");
  if (type == 'c') {
    if (f->sign) bad_spec(loc, "Sign not allowed with integer format specifier 'c'");
    if (f->alt) bad_spec(loc, "Alternate form (#) not allowed with integer format specifier 'c'");
    if (neg || v > 0x10FFFF) cy_raise(CY_E_OVERFLOW, loc, "%%c arg not in range(0x110000)");
    if (v >= 0xD800 && v <= 0xDFFF) cy_raise(CY_E_VALUE, loc, "%%c arg is a surrogate code point"); /* as in cy_chr */
    n = encode((u32)v, body);
    Spec g = *f;
    if (g.width >= 0) g.width += n - 1; /* put_number counts bytes */
    put_number(sb, &g, prefix, 0, body, 0, n);
    return;
  }
  if (neg) prefix[np++] = '-';
  else if (f->sign && f->sign != '-') prefix[np++] = f->sign;
  int shift = type == 'b' ? 1 : type == 'o' ? 3 : type == 'x' || type == 'X' ? 4 : 0;
  if (shift) {
    if (f->alt) { prefix[np++] = '0'; prefix[np++] = (char)type; }
    n = put_base(body, v, shift, type == 'X' ? "0123456789ABCDEF" : "0123456789abcdef");
  } else n = put_u64(body, v);
  put_number(sb, f, prefix, np, body, n, n);
}

/* n characters at the end of a field of this width; a minus sign goes in front of zeros and behind spaces */
static void put_field(CySB* sb, const char* body, i64 n, bool neg, int width, char fill) {
  const i64 pad = width - n - neg > 0 ? width - n - neg : 0;
  cy_sb_reserve(sb, pad + n + neg + 8);
  char* p = sb->p + sb->len;
  if (neg && fill == '0') *p++ = '-';
  for (i64 i = 0; i < pad; i++) *p++ = fill;
  if (neg && fill != '0') *p++ = '-';
  copy(p, body, n);
  sb->len += pad + n + neg;
}
void cy_sb_pad(CySB* sb, u64 v, bool neg, int width, int how) {
  if (CY_LIKELY(v < 100000000 && !neg && !(how & 3) && (u32)width <= 8 && sb->cap - sb->len >= 32)) {
    const u64 d = digits8((u32)v), front = (d | 1ull << 56) & (0 - (d | 1ull << 56)); /* a bit in the first digit that counts */
    const int zeros = __builtin_ctzll(front) & ~7, own = 8 - zeros / 8, n = own > width ? own : width;
    const u64 empty = (1ull << zeros) - 1;
    const u64 t = how & 4 ? d | ASCII0 : ((d | ASCII0) & ~empty) | (0x2020202020202020 & empty);
    wr8(sb->p + sb->len, t >> 8 * (8 - n));
    sb->len += n;
    return;
  }
  char body[72];
  const int n = how & 3 ? put_base(body, v, 4, how & 2 ? "0123456789ABCDEF" : "0123456789abcdef") : put_u64(body, v);
  put_field(sb, body, n, neg, width, how & 4 ? '0' : ' ');
}
void cy_sb_fixed(CySB* sb, f64 v, int width, int prec, const CyLoc* loc) {
  char body[64];
  u64 w, q;
  if (v - v == 0 && fixed_small(bits_of(v) & ~(1ull << 63), prec, &w, &q)) {
    int n = put_u64(body, w);
    if (prec) { body[n] = '.'; put_digits(body + n + 1, q, prec); n += prec + 1; }
    put_field(sb, body, n, signbit(v), width, ' ');
    return;
  }
  const Spec f = { .width = width, .prec = prec, .fill = " ", .nfill = 1, .align = '>', .type = 'f' };
  fmt_float(sb, v, &f, "float", loc);
}
CY_FUNC_FN(void, cy_fmt_i64, CY_V(CySB*, sb), CY_V(i64, v), CY_S(spec), CY_V(const CyLoc*, loc)) {
  if (spec.b == CY_S_TAG(0)) { cy_sb_i64(sb, v); return; }
  Spec f;
  parse_spec(spec, &f, '>', 'd', "int", loc);
  fmt_int(sb, magnitude(v), v < 0, &f, loc);
}
CY_FUNC_FN(void, cy_fmt_bool, CY_V(CySB*, sb), CY_V(i64, v), CY_S(spec), CY_V(const CyLoc*, loc)) { /* the number 0 or 1; only an error says that it is a bool */
  Spec f;
  parse_spec(spec, &f, '>', 'd', "bool", loc);
  fmt_int(sb, magnitude(v), false, &f, loc);
}
CY_FUNC_FN(void, cy_fmt_u64, CY_V(CySB*, sb), CY_V(u64, v), CY_S(spec), CY_V(const CyLoc*, loc)) {
  if (spec.b == CY_S_TAG(0)) { cy_sb_u64(sb, v); return; }
  Spec f;
  parse_spec(spec, &f, '>', 'd', "int", loc);
  fmt_int(sb, v, false, &f, loc);
}
CY_FUNC_FN(void, cy_fmt_f64, CY_V(CySB*, sb), CY_V(f64, v), CY_S(spec), CY_V(const CyLoc*, loc)) {
  if (spec.b == CY_S_TAG(0)) { cy_sb_f64(sb, v); return; }
  u64 whole, frac;
  const int places = (int)(spec.a >> 8 & 255) - '0';
  if (spec.b == CY_S_TAG(3) && (spec.a & 0xFF00FF) == ('.' | 'f' << 16) && (u32)places - 1 < 9 && fixed_small(bits_of(v) & ~(1ull << 63), places, &whole, &frac)) {
    sb_room(sb, 48); /* the most common spec by far */
    char* to = sb->p + sb->len;
    *to = '-';
    to += signbit(v) != 0;
    to += put_u64(to, whole);
    *to = '.';
    put_digits(to + 1, frac, places);
    sb->len = to + 1 + places - sb->p;
    return;
  }
  Spec f;
  parse_spec(spec, &f, '>', 0, "float", loc);
  fmt_float(sb, v, &f, "float", loc);
}
CY_FUNC_FN(void, cy_fmt_str, CY_V(CySB*, sb), CY_S(v), CY_S(spec), CY_V(const CyLoc*, loc)) {
  if (spec.b == CY_S_TAG(0)) { cy_sb_str(sb, v); return; }
  Spec f;
  parse_spec(spec, &f, '<', 's', "str", loc);
  if (f.type != 's') bad_type(loc, f.type, "str");
  if (f.sign) bad_spec(loc, f.sign == ' ' ? "Space not allowed in string format specifier" : "Sign not allowed in string format specifier");
  if (f.no_neg_zero) bad_spec(loc, "Negative zero coercion (z) not allowed in string format specifier");
  if (f.alt) bad_spec(loc, "Alternate form (#) not allowed in string format specifier");
  if (f.align == '=') bad_spec(loc, "'=' alignment not allowed in string format specifier");
  const Txt t = OPEN(v);
  i64 chars = f.width >= 0 || f.prec >= 0 ? cy_str_len(v) : 0, len = t.n;
  if (f.prec >= 0 && f.prec < chars) { len = offset_of(v, f.prec, chars); chars = f.prec; }
  i64 pad = f.width > chars ? f.width - chars : 0, left = f.align == '>' ? pad : f.align == '^' ? pad / 2 : 0;
  sb_fill(sb, f.fill, f.nfill, left);
  cy_sb_lit(sb, t.p, len);
  sb_fill(sb, f.fill, f.nfill, pad - left);
  KEEP_TEXT(v);
}

