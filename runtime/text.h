/* Texts: the inline part. Included by cypra.h, which defines the value itself (CyS); everything longer is in str.c.

   SHORT, up to 15 bytes: the UTF-8 bytes themselves, 0-7 in a, 8-14 in the low bytes of b, unused ones 0; the top byte of b is 0x80 + length.
   In memory the bytes start at the address of the value: all machines that Cypra runs on are little endian.
   LONG, 16 bytes and more: a is the address of the bytes. b holds their number (36 bits: a heap has less than 64 GB), the number of UTF-8
   continuation bytes among them (25 bits: 0 for ASCII, CY_S_MANY when they are more or were not counted) and two flags. CY_S_WHOLE: the bytes
   follow the header of an object that was made for this text, which keeps its hash. CY_S_ROOM: they are the start of a buffer in which
   cy_str_append may extend the text in place. The top bit is 0.

   A text of up to 15 bytes is ALWAYS short. So two texts are equal if both words are; if not and one of them is short, they differ.
   { 0, 0 } is no text: None of a `str?`, a missing late field, a variable without a value.
   The bytes of a long text lie in a CY_T_BYTES object, in static memory or inside of a longer text, and never change once a text shows them.
   In type tables a text is one entry, its offset + 1; the collector follows a only when the top bit of b is 0. */
#ifndef CYPRA_TEXT_H
#define CYPRA_TEXT_H

#define CY_S_TAG(n) ((u64)(0x80 | (n)) << 56)
#define CY_S_SIZE (((u64)1 << 36) - 1)
#define CY_S_MANY (((u64)1 << 25) - 1)
#define CY_S_CONT(b) ((b) >> 36 & CY_S_MANY)
#define CY_S_WHOLE ((u64)1 << 61)
#define CY_S_ROOM ((u64)1 << 62)
/* CY_S_ROOM: so far in front of the text is the number of used bytes of its buffer, then the capacity */
#define CY_S_USED 24
#define CY_S_HIGH 0x8080808080808080ull
/* A short text and a long one from their words */
#define CY_SS(x, y) ((CyS){ x, y })
#define CY_SL(q, y) ((CyS){ (u64)(uintptr_t)(q), y })
/* Address of the bytes of a long text */
#define CY_S_PTR(s) ((const char*)(uintptr_t)(s).a)
#define CY_S_NONE CY_SS(0, 0)
#define CY_S_EMPTY CY_SS(0, CY_S_TAG(0))
/* Address of the bytes. s is a variable; those of a short text are inside of it. */
#define CY_S_DATA(s) ((i64)(s).b < 0 ? (const char*)&(s) : CY_S_PTR(s))

CY_INLINE bool cy_s_has(CyS s) { return s.b != 0; }
CY_INLINE bool cy_s_short(CyS s) { return (i64)s.b < 0; }
/* Number of bytes */
CY_INLINE i64 cy_s_size(CyS s) { return (i64)s.b < 0 ? (i64)(s.b >> 56 & 15) : (i64)(s.b & CY_S_SIZE); }
/* Neither empty nor None */
CY_INLINE bool cy_s_truth(CyS s) { return s.b << 1 != 0; }
CY_INLINE bool cy_s_ascii(CyS s) { return !((i64)s.b < 0 ? (s.a | s.b << 8) & CY_S_HIGH : CY_S_CONT(s.b)); }
/* One ASCII character */
CY_INLINE CyS cy_s_char(u8 c) { return CY_SS(c, CY_S_TAG(1)); }
/* Byte i, 0 <= i < size, which is 0 to 15 for a short text */
CY_INLINE u8 cy_s_byte(CyS s, i64 i) { return (i64)s.b < 0 ? (u8)((i & 8 ? s.b : s.a) >> (i & 7) * 8) : (u8)CY_S_PTR(s)[i]; }
/* 16 bytes of ones, 16 of zeros: the mask for the first n of 16 bytes starts 16 - n behind the front */
extern const u64 cy_text_mask[4];
/* The bytes of a C string constant; n is known at compile time */
CY_INLINE CyS cy_s_lit(const char* z, size_t n) {
  CyS s = CY_SL(z, (u64)n);
  if (n > 15) return s;
  s = CY_SS(0, 0);
  memcpy(&s, z, n);
  s.b |= CY_S_TAG(n);
  return s;
}
#define CY_S_LIT(ascii) cy_s_lit(ascii, sizeof(ascii) - 1)

/* The functions of the runtime take a text as two numbers and return it as the two parts of a complex number, and so do the functions of the
   program return it. These are ordinary values for the C compiler. A struct gcc often keeps in memory: it writes two words and reads them back
   as one vector, which a processor cannot forward. The load then waits until all instructions before it are done, which made programs that miss
   the cache up to three times slower.
     CY_TEXT(name, CY_S(s), CY_V(i64, n))         declares CyR name_(u64 s_a, u64 s_b, i64 n) and what callers use, CyS name(CyS s, i64 n)
     CY_FUNC(bool, name, ...)                     the same for a function that returns something else
     CY_TEXT_FN(...) { }, CY_FUNC_FN(...) { }     define them; the body sees the parameters of the second form */
typedef _Complex unsigned long long CyR;
CY_INLINE CyR cy_r(CyS s) { CyR r; __real__ r = s.a; __imag__ r = s.b; return r; }
CY_INLINE CyS cy_s(CyR r) { return CY_SS(__real__ r, __imag__ r); }
#define CY_S(name) (S, CyS, name)
#define CY_V(type, name) (V, type, name)
#define CY_PAR(x) CY_PAR_ x
#define CY_PAR_(kind, type, name) type name
#define CY_RAW(x) CY_RAW_ x
#define CY_RAW_(kind, type, name) CY_RAW_##kind(type, name)
#define CY_RAW_S(type, name) u64 name##_a, u64 name##_b
#define CY_RAW_V(type, name) type name
#define CY_ARG(x) CY_ARG_ x
#define CY_ARG_(kind, type, name) CY_ARG_##kind(name)
#define CY_ARG_S(name) (name).a, (name).b
#define CY_ARG_V(name) name
#define CY_BACK(x) CY_BACK_ x
#define CY_BACK_(kind, type, name) CY_BACK_##kind(name)
#define CY_BACK_S(name) CY_SS(name##_a, name##_b)
#define CY_BACK_V(name) name
#define CY_EACH1(F, x) F(x)
#define CY_EACH2(F, x, ...) F(x), CY_EACH1(F, __VA_ARGS__)
#define CY_EACH3(F, x, ...) F(x), CY_EACH2(F, __VA_ARGS__)
#define CY_EACH4(F, x, ...) F(x), CY_EACH3(F, __VA_ARGS__)
#define CY_EACH5(F, x, ...) F(x), CY_EACH4(F, __VA_ARGS__)
#define CY_EACH6(F, x, ...) F(x), CY_EACH5(F, __VA_ARGS__)
#define CY_EACH_(a, b, c, d, e, f, N, ...) N
#define CY_EACH(F, ...) CY_EACH_(__VA_ARGS__, CY_EACH6, CY_EACH5, CY_EACH4, CY_EACH3, CY_EACH2, CY_EACH1)(F, __VA_ARGS__)
#define CY_TEXT(name, ...) \
  CyR name##_(CY_EACH(CY_RAW, __VA_ARGS__)); CY_INLINE CyS name(CY_EACH(CY_PAR, __VA_ARGS__)) { return cy_s(name##_(CY_EACH(CY_ARG, __VA_ARGS__))); }
#define CY_FUNC(type, name, ...) \
  type name##_(CY_EACH(CY_RAW, __VA_ARGS__)); CY_INLINE type name(CY_EACH(CY_PAR, __VA_ARGS__)) { return name##_(CY_EACH(CY_ARG, __VA_ARGS__)); }
#define CY_TEXT_FN(name, ...) static CyS name##_text(CY_EACH(CY_PAR, __VA_ARGS__)); \
  CyR name##_(CY_EACH(CY_RAW, __VA_ARGS__)) { return cy_r(name##_text(CY_EACH(CY_BACK, __VA_ARGS__))); } static CyS name##_text(CY_EACH(CY_PAR, __VA_ARGS__))
#define CY_FUNC_FN(type, name, ...) static type name##_text(CY_EACH(CY_PAR, __VA_ARGS__)); \
  type name##_(CY_EACH(CY_RAW, __VA_ARGS__)) { return name##_text(CY_EACH(CY_BACK, __VA_ARGS__)); } static type name##_text(CY_EACH(CY_PAR, __VA_ARGS__))

/* ------------------------------------------------------------------ comparison and hash */

CY_FUNC(bool, cy_str_same, CY_S(a), CY_S(b))                   /* two long texts with the same number of bytes */
CY_INLINE bool cy_str_eq(CyS a, CyS b) {
  if (((a.a ^ b.a) | (a.b ^ b.b)) == 0) return true;
  return (i64)(a.b | b.b) >= 0 && !((a.b ^ b.b) & CY_S_SIZE) && cy_str_same(a, b);
}
CY_FUNC(int, cy_str_cmp, CY_S(a), CY_S(b))                     /* code point order */
/* The first 8 bytes as a number that sorts like the text */
CY_INLINE u64 cy_s_head(CyS s) {
  u64 x = s.a;
  if ((i64)s.b >= 0) memcpy(&x, CY_S_PTR(s), 8);
  return __builtin_bswap64(x);
}
CY_INLINE bool cy_str_lt(CyS a, CyS b) {
  const u64 x = cy_s_head(a), y = cy_s_head(b);
  if (x != y) return x < y;
  return (i64)(a.b & b.b) < 0 ? __builtin_bswap64(a.b) < __builtin_bswap64(b.b) : cy_str_cmp(a, b) < 0; /* the length comes last */
}

extern u64 cy_text_seed[2];                       /* set by cy_text_seeds() before the program starts, if it hashes texts */
void cy_text_seeds(void);
CY_FUNC(u64, cy_str_hash_long, CY_S(s))
/* From the 32 bits that a long text keeps in its header, 0: not computed yet. The same bits twice will do for a dictionary: it takes the slot
   from the lower half and compares those bits of the upper half that did not choose the slot. */
CY_INLINE u64 cy_hash_whole(u32 half) { return (u64)half << 32 | half; }
/* The hash of n >= 16 bytes: what comes after the blocks of a longer text. h: the seed, or what the blocks have made of it; len: all bytes */
#define CY_HASH1 0xA24BAED4963EE407ull
#define CY_HASH2 0x9FB21C651E98DF25ull
#define CY_HASH3 0xD3833E804F4C574Bull
CY_INLINE u64 cy_rd8(const char* p) { u64 x; memcpy(&x, p, 8); return x; }
/* n < 8 bytes as a number; overlapping bytes land on themselves */
CY_INLINE u64 cy_rd_few(const char* p, i64 n) {
  u32 a, b;
  if (n >= 4) { memcpy(&a, p, 4); memcpy(&b, p + n - 4, 4); return a | (u64)b << 8 * (n - 4); }
  return n > 0 ? (u64)(u8)p[0] | (u64)(u8)p[n >> 1] << 8 * (n >> 1) | (u64)(u8)p[n - 1] << 8 * (n - 1) : 0;
}
CY_INLINE u64 cy_mum(u64 a, u64 b) { const __uint128_t m = (__uint128_t)a * b; return (u64)m ^ (u64)(m >> 64); }
CY_INLINE u64 cy_hash_rest(const char* p, i64 n, u64 h, u64 len) {
  for (; n >= 24; n -= 16, p += 16) h = cy_mum(cy_rd8(p) ^ CY_HASH1, cy_rd8(p + 8) ^ h);
  /* one or two words are left, and up to 7 bytes */
  const char* last = p + (n & 24);
  return cy_mum(cy_mum(cy_rd8(p) ^ CY_HASH2, cy_rd8(last - 8) ^ h), cy_rd_few(last, n & 7) ^ h ^ CY_HASH3 ^ len); /* no load that needs two of the words fill() wrote */
}
CY_INLINE u32 cy_hash_half(u64 h) { const u32 r = (u32)(h ^ h >> 32); return r + !r; }
CY_INLINE u64 cy_str_hash(CyS s) {
  if (CY_UNLIKELY((i64)s.b >= 0)) {
    const u32 h = s.b & CY_S_WHOLE ? __atomic_load_n((const u32*)(uintptr_t)(s.a - 4), __ATOMIC_RELAXED) : 0;
    return h ? cy_hash_whole(h) : cy_str_hash_long(s);
  }
  /* The factor s.b ^ seed is the same for all texts of one kind and may be a bad one; the second multiplication mends that. */
  const __uint128_t m = (__uint128_t)(s.a ^ cy_text_seed[0]) * (s.b ^ cy_text_seed[1]);
  const u64 h = ((u64)m ^ (u64)(m >> 64)) * 0x9FB21C651E98DF25ull;
  return h ^ h >> 32;
}

/* A long text whose bytes lie inside of a larger one, or None */
CY_INLINE bool cy_s_part(CyS s) { return !(s.b & ((u64)1 << 63 | CY_S_WHOLE | CY_S_ROOM)); }
/* For tables: the hash of a long text, and whether a key is that text. Views (bg_str_view in gen.h) of up to 32 bytes need no call. */
CY_INLINE u64 cy_long_hash(CyS s) {
  const i64 n = (i64)(s.b & CY_S_SIZE);
  if (s.b & (CY_S_WHOLE | CY_S_ROOM) || n < 16 || n > 32) return cy_str_hash(s);
  return cy_hash_whole(cy_hash_half(cy_hash_rest(CY_S_PTR(s), n, cy_text_seed[0], (u64)n)));
}
CY_INLINE bool cy_long_same(CyS a, CyS s) {
  const u64 n = s.b & CY_S_SIZE;
  if (n < 16 || n > 32) return cy_str_eq(a, s);
  if ((i64)a.b < 0 || (a.b & CY_S_SIZE) != n) return false;
  typedef u64 Pair __attribute__((vector_size(16), aligned(1), may_alias));
  const char *p = CY_S_PTR(a), *q = CY_S_PTR(s);
  const Pair d = (*(const Pair*)p ^ *(const Pair*)q) | (*(const Pair*)(p + n - 16) ^ *(const Pair*)(q + n - 16));
  return (d[0] | d[1]) == 0;
}
/* The text for a table that is going to keep it: a view of a much larger text becomes a text of its own. */
CY_TEXT(cy_str_keep_view, CY_S(s))
CY_INLINE CyS cy_str_keep(CyS s) { return cy_s_part(s) ? cy_str_keep_view(s) : s; }

/* What the thread remembers about its lookups of pieces, see textkey.h. Windows emulates __thread with slow calls: no guesses in threads there. */
#ifdef CY_MT
#define CY_SOUGHT_BITS 14 /* a new thread has to clear them */
#else
#define CY_SOUGHT_BITS 15
#endif
#if defined(_WIN32) && defined(CY_MT)
#define CY_SOUGHT_OFF
#define CY_ASTRAY(mask) true
#else
/* Is a look ahead worth it for a table with this mask? The keys do not come in the order of its entries, and there are too many to remember. */
#define CY_ASTRAY(mask) ((mask) >= 2 * (i64)CY_SOUGHT && cy_sought.fails != 0)
#endif
#define CY_SOUGHT ((u64)1 << 13)
/* known: tables that have been asked more than 64 times, by address; one that lives for some lookups only is not worth a guess */
typedef struct CySought { u64 next; u32 fails, wait; struct { const void* table; u64 lookups; } known[8]; u32 at[1 << CY_SOUGHT_BITS]; } CySought;
#ifndef CY_SOUGHT_OFF
#ifdef CY_MT
static __thread CY_UNUSED CySought cy_sought;
#else
static CY_UNUSED CySought cy_sought;
#endif
#endif
CY_INLINE u64 cy_sought_place(CyS s, const void* table) {
  return ((s.a ^ (s.b << 29 | s.b >> 35) ^ (u64)(uintptr_t)table) * 0xA24BAED4963EE407ull) >> (64 - CY_SOUGHT_BITS);
}
/* a: the key of an entry, or no text; s: a piece. May say no when they are the same. */
CY_INLINE bool cy_piece_same(CyS a, CyS s) {
  if (((a.a ^ s.a) | (a.b ^ s.b)) == 0) return true;
  if ((i64)(a.b | s.b) < 0) return false;
  const u64 n = s.b & CY_S_SIZE;
  if (n < 16 || n > 32 || (a.b & CY_S_SIZE) != n) return false;
  typedef u64 Pair __attribute__((vector_size(16), aligned(1), may_alias));
  const char *p = CY_S_PTR(a), *q = CY_S_PTR(s);
  const Pair d = (*(const Pair*)p ^ *(const Pair*)q) | (*(const Pair*)(p + n - 16) ^ *(const Pair*)(q + n - 16));
  return (d[0] | d[1]) == 0;
}

/* ------------------------------------------------------------------ characters */

CY_FUNC(i64, cy_str_len_slow, CY_S(s))
/* The tests are the ones of cy_s_ascii_at, so that s[i] after i < len(s) does not repeat them. */
CY_INLINE i64 cy_str_len(CyS s) {
  if ((i64)s.b < 0) { if (CY_LIKELY(!((s.a | s.b << 8) & CY_S_HIGH))) return (i64)(s.b >> 56 & 15); }
  else if (CY_LIKELY(!CY_S_CONT(s.b))) return (i64)(s.b & CY_S_SIZE);
  else if (CY_LIKELY(CY_S_CONT(s.b) != CY_S_MANY)) return (i64)((s.b & CY_S_SIZE) - CY_S_CONT(s.b));
  return cy_str_len_slow(s);
}
CY_TEXT(cy_str_char_slow, CY_S(s), CY_V(i64, i), CY_V(const CyLoc*, loc))
/* Byte i of an ASCII text, or -1: what everything that looks at s[i] tries first. A negative i counts from the end; when it is not known
   before the program runs, that is left to the functions for the other cases. */
CY_INLINE i64 cy_s_ascii_at(CyS s, i64 i) {
  if (__builtin_constant_p(i) && i < 0) i += cy_s_size(s);
  if ((i64)s.b < 0) {
    if (CY_LIKELY((u64)i < (s.b >> 56 & 15) && !((s.a | s.b << 8) & CY_S_HIGH))) return (u8)((i & 8 ? s.b : s.a) >> (i & 7) * 8);
  } else if (CY_LIKELY((u64)i < (s.b & CY_S_SIZE) && !CY_S_CONT(s.b))) return (u8)CY_S_PTR(s)[i];
  return -1;
}
/* s[i]. ASCII texts need no call; long texts that are not ASCII remember where the last access was. */
CY_INLINE CyS cy_str_at(CyS s, i64 i, const CyLoc* loc) {
  const i64 c = cy_s_ascii_at(s, i);
  return CY_LIKELY(c >= 0) ? cy_s_char((u8)c) : cy_str_char_slow(s, i, loc);
}
/* Iteration: the character at byte offset *pos, which advances. Call only while *pos < cy_s_size(s). */
CY_TEXT(cy_str_from, CY_S(s), CY_V(i64, pos))     /* the character that starts at this offset */
CY_INLINE CyS cy_str_next(CyS s, i64* pos) {
  const u8 c = cy_s_byte(s, *pos);
  if (CY_LIKELY(c < 128)) { ++*pos; return cy_s_char(c); }
  const CyS r = cy_str_from(s, *pos);
  *pos += (i64)(r.b >> 56 & 15);
  return r;
}
CY_FUNC(i64, cy_ord_slow, CY_S(s), CY_V(const CyLoc*, loc))
CY_INLINE i64 cy_ord(CyS s, const CyLoc* loc) { return CY_LIKELY(s.b == CY_S_TAG(1)) ? (i64)s.a : cy_ord_slow(s, loc); }
CY_TEXT(cy_chr_slow, CY_V(i64, c), CY_V(const CyLoc*, loc))
CY_INLINE CyS cy_chr(i64 c, const CyLoc* loc) { return CY_LIKELY((u64)c < 128) ? cy_s_char((u8)c) : cy_chr_slow(c, loc); }

/* ------------------------------------------------------------------ operations (str.c) */

CY_TEXT(cy_str_new, CY_V(const char*, data), CY_V(i64, len))        /* copies; must be valid UTF-8 */
CY_TEXT(cy_str_new_lossy, CY_V(const char*, data), CY_V(i64, len))  /* invalid UTF-8 becomes U+FFFD */
CY_TEXT(cy_str_owned, CY_V(const char*, data), CY_V(i64, len), CY_V(i64, conts)) /* data is the payload of a CY_T_BYTES object made for it: used as it is when long enough */
CY_TEXT(cy_str_z, CY_V(const char*, z))                      /* from a C string, lossy; NULL gives "" */
CY_FUNC(const char*, cy_cstr, CY_S(s))                       /* NUL-terminated copy */
CY_TEXT(cy_str_concat, CY_S(a), CY_S(b))
CY_TEXT(cy_str_append, CY_S(a), CY_S(b))                  /* the same for a += b: amortised O(len b) */
CY_TEXT(cy_str_repeat, CY_S(s), CY_V(i64, n), CY_V(const CyLoc*, loc))
CY_TEXT(cy_str_slice, CY_S(s), CY_V(i64, lo), CY_V(i64, hi), CY_V(i64, step), CY_V(int, has), CY_V(const CyLoc*, loc))
CY_FUNC(bool, cy_str_contains, CY_S(s), CY_S(sub))
CY_FUNC(i64, cy_str_find, CY_S(s), CY_S(sub), CY_V(i64, start))       /* code point index or -1 */
CY_FUNC(i64, cy_str_rfind, CY_S(s), CY_S(sub))
CY_FUNC(i64, cy_str_index, CY_S(s), CY_S(sub), CY_V(const CyLoc*, loc)) /* raises ValueError */
CY_FUNC(i64, cy_str_count, CY_S(s), CY_S(sub))
CY_FUNC(bool, cy_str_startswith, CY_S(s), CY_S(p))
CY_FUNC(bool, cy_str_endswith, CY_S(s), CY_S(p))
CY_TEXT(cy_str_upper, CY_S(s))                          /* full Unicode case mapping */
CY_TEXT(cy_str_lower, CY_S(s))
CY_TEXT(cy_str_title, CY_S(s))
CY_TEXT(cy_str_capitalize, CY_S(s))
CY_TEXT(cy_str_strip, CY_S(s), CY_S(chars), CY_V(int, sides))    /* chars None = whitespace; sides bit0 left, bit1 right */
CY_TEXT(cy_str_replace, CY_S(s), CY_S(from), CY_S(to), CY_V(i64, max)) /* max < 0 = all */
CY_FUNC(CyListStr*, cy_str_split, CY_S(s), CY_S(sep), CY_V(i64, max), CY_V(const CyLoc*, loc)) /* sep None = whitespace runs */
/* for w in s.split() without a list. The words are in this struct on the stack, where the collector sees them. c: the separator, -1: white space */
#define CY_SPLIT_ROOM 128
typedef struct CySplit { CyS s; i64 at, from, k, n; u64 before; CyListStr* list; int c; bool done; CyS w[CY_SPLIT_ROOM]; } CySplit;
CY_INLINE void cy_split_start(CySplit* x, CyS s, int c) {
  x->s = s; x->at = 0; x->from = c < 0 ? -1 : 0; x->k = x->n = 0; x->before = 1; x->list = NULL; x->c = c; x->done = false;
}
bool cy_split_more(CySplit* x);
CY_FUNC(CyListStr*, cy_str_splitlines, CY_S(s))
CY_TEXT(cy_str_join, CY_S(sep), CY_V(CyListStr*, parts))
CY_TEXT(cy_str_pad, CY_S(s), CY_V(i64, width), CY_S(fill), CY_V(int, mode), CY_V(const CyLoc*, loc)) /* 0 ljust, 1 rjust, 2 center */
CY_TEXT(cy_str_zfill, CY_S(s), CY_V(i64, width))
CY_FUNC(bool, cy_str_is_slow, CY_S(s), CY_V(int, what))             /* 0 digit, 1 alpha, 2 alnum, 3 space, 4 upper, 5 lower */
CY_INLINE bool cy_char_is(u64 c, int what) {
  switch (what) {
    case 0: return c - '0' < 10;
    case 1: return (c | 32) - 'a' < 26;
    case 2: return (c | 32) - 'a' < 26 || c - '0' < 10;
    case 3: return c <= 32 && (0x1F0003E00ull >> c & 1);
    case 4: return c - 'A' < 26;
    default: return c - 'a' < 26;
  }
}
/* A single ASCII character is tested in place, and the first one of a short text: often that is enough. what is a constant */
CY_INLINE bool cy_str_is(CyS s, int what) {
  if (CY_LIKELY(s.b == CY_S_TAG(1))) return cy_char_is(s.a, what);
  if ((i64)s.b < 0 && what < 4 && (s.a & 255) < 128 && !cy_char_is(s.a & 255, what)) return false;
  return cy_str_is_slow(s, what);
}
CY_TEXT(cy_str_removeprefix, CY_S(s), CY_S(p))
CY_TEXT(cy_str_removesuffix, CY_S(s), CY_S(p))
CY_FUNC(CyListU8*, cy_str_encode, CY_S(s))
CY_TEXT(cy_decode, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(const CyLoc*, loc)) /* invalid UTF-8 raises ValueError */
f64 cy_scaled(u64 w, bool neg, i64 q); /* w * 10^q, correctly rounded: float(f"{w}e{q}") */
CY_FUNC(bool, cy_bytes_are, CY_V(const u8*, bytes), CY_V(i64, n), CY_S(s))
CY_TEXT(cy_str_part, CY_S(s), CY_V(i64, a), CY_V(i64, n), CY_V(const CyLoc*, loc)) /* s.encode()[a:a + n].decode() */
/* data[a:b] == s.encode(). A text that is known while compiling is compared in one or two words. */
CY_INLINE bool bg_bytes_eq(const u8* p, i64 n, CyS s) {
  if (n != cy_s_size(s)) return false;
  if (__builtin_constant_p(s.a) && __builtin_constant_p(s.b) && cy_s_short(s)) return memcmp(p, CY_S_DATA(s), (size_t)cy_s_size(s)) == 0;
  return cy_bytes_are(p, n, s);
}
CY_TEXT(cy_number_view, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(i64, base), CY_V(const CyLoc*, loc)) /* a text that lies in the list: for one call only */
CY_INLINE CyS cy_bytes_decode(const CyListU8* b, const CyLoc* loc) { return cy_decode(b->data, CY_LEN(b), loc); }
CY_TEXT(cy_decode_last, CY_V(const u8*, bytes), CY_V(i64, n), CY_V(const CyLoc*, loc)) /* the same when nobody writes the bytes any more: a long text keeps them */
CY_TEXT(cy_bytes_decode_lossy, CY_V(CyListU8*, b))             /* invalid UTF-8 becomes U+FFFD: errors="replace" */
CY_FUNC(i64, cy_parse_int, CY_S(s), CY_V(i64, base), CY_V(const CyLoc*, loc))  /* Python int(): spaces, sign, underscores, 0x with base 0/16 */
CY_FUNC(f64, cy_parse_float, CY_S(s), CY_V(const CyLoc*, loc))          /* correctly rounded; inf, nan */
CY_TEXT(cy_int_base, CY_V(i64, v), CY_V(int, base))                     /* hex/oct/bin with prefix */

/* String builder. Lives on the C stack; a spilled buffer is a GC object found by the conservative stack scan. */
typedef struct CySB { char* p; i64 len; i64 cap; char inl[200]; } CySB;
struct CyExc;
void cy_describe_exc(struct CyExc* e, CySB* sb); /* "ValueError: message (detail)" */
void cy_sb_reserve(CySB* sb, i64 extra);
CY_INLINE void cy_sb_init(CySB* sb) { sb->p = sb->inl; sb->len = 0; sb->cap = (i64)sizeof sb->inl; }
/* Out of line in generated programs: a print() appends many pieces and inlining them all makes compilation slow. */
#ifdef CY_SB_INLINE
#define CY_SB_FN CY_INLINE
#else
#define CY_SB_FN static CY_UNUSED __attribute__((noinline))
#endif
CY_SB_FN void cy_sb_lit(CySB* sb, const char* s, i64 n) {
  if (CY_UNLIKELY(sb->len + n > sb->cap)) cy_sb_reserve(sb, n);
  memcpy(sb->p + sb->len, s, (size_t)n); sb->len += n;
}
CY_SB_FN void cy_sb_str(CySB* sb, CyS s) {
  if (CY_LIKELY((i64)s.b < 0 && sb->cap - sb->len >= 16)) { /* both words; what lies behind the text is written over later */
    /* One after the other: a text that was just made, or passed to here, was written as two words. A load of all 16 bytes would have to wait
       until both have left the store buffer, which took a seventh of the time of a program that renders JSON. */
    u64 a = s.a, b = s.b;
    __asm__("" : "+r"(a), "+r"(b));
    memcpy(sb->p + sb->len, &a, 8);
    memcpy(sb->p + sb->len + 8, &b, 8);
    sb->len += (i64)(s.b >> 56 & 15);
    return;
  }
  const i64 n = cy_s_size(s);
  if (CY_UNLIKELY(sb->len + n > sb->cap)) cy_sb_reserve(sb, n);
  memcpy(sb->p + sb->len, CY_S_DATA(s), (size_t)n); sb->len += n;
}
/* The same for a place that runs often: a short text needs no call */
CY_INLINE void cy_sb_add(CySB* sb, CyS s) {
  if (CY_LIKELY((i64)s.b < 0 && sb->cap - sb->len >= 16)) { memcpy(sb->p + sb->len, &s, 16); sb->len += (i64)(s.b >> 56 & 15); }
  else cy_sb_str(sb, s);
}
void cy_sb_i64(CySB* sb, i64 v);
void cy_sb_u64(CySB* sb, u64 v);
/* A number in a text that is put together: one digit needs no call */
CY_INLINE void cy_sb_num(CySB* sb, i64 v) {
  if ((u64)v < 10 && sb->len < sb->cap) sb->p[sb->len++] = (char)('0' + v); else cy_sb_i64(sb, v);
}
void cy_sb_f64(CySB* sb, f64 v);                 /* Python repr: shortest round-trip, 1.0, 1e+16, inf, nan */
void cy_sb_f32(CySB* sb, f32 v);
void cy_sb_bool(CySB* sb, bool v);
CY_FUNC(void, cy_sb_repr, CY_V(CySB*, sb), CY_S(s))                /* quoted and escaped like Python, single quotes preferred */
void cy_sb_bytes(CySB* sb, const CyListU8* b);   /* bytes as Python shows them: b'ab\x00' */
void cy_sb_ptr(CySB* sb, const void* p);
CY_TEXT(cy_sb_finish, CY_V(CySB*, sb))
CY_TEXT(cy_sb_text, CY_V(const CySB*, sb), CY_V(i64, cut))             /* a copy of the text in sb without its last bytes; sb stays as it is */
/* A list of texts that the program only fills and joins (cgen/pieces.rs): data, length and room are those of a CySB, the text itself. */
void cy_pieces_add(CyListStr* l, const char* p, i64 n);
CY_TEXT(cy_pieces_text, CY_V(const CyListStr*, l), CY_V(i64, cut))
CY_INLINE void cy_pieces_put(CyListStr* l, CyS s) {
  const i64 n = CY_LEN(l);
  if (CY_LIKELY((i64)s.b < 0 && CY_CAP(l) - n >= 16)) { /* both words, as in cy_sb_str */
    memcpy((char*)l->data + n, &s, 16);
    CY_SET_LEN(l, n + (i64)(s.b >> 56 & 15));
  } else cy_pieces_add(l, CY_S_DATA(s), cy_s_size(s));
}
CyListU8* cy_sb_encode(CySB* sb);                /* the text as list[u8] */
CY_TEXT(cy_str_join_few, CY_V(const CyS*, v), CY_V(i64, k)) /* k > 0 finished texts one after the other */
/* a + the text in sb, which is not used again. grow: more will follow, as in cy_str_append */
CY_TEXT(cy_str_add, CY_S(a), CY_V(CySB*, sb), CY_V(bool, grow))
/* n <= 16 bytes; s has 8 of them for up to 8, else 16 */
CY_INLINE void cy_sb_put(CySB* sb, const char* s, i64 n) {
  const i64 room = n <= 8 ? 8 : 16;
  if (CY_UNLIKELY(sb->cap - sb->len < room)) cy_sb_reserve(sb, room);
  memcpy(sb->p + sb->len, s, (size_t)room);
  sb->len += n;
}
void cy_sb_chr_slow(CySB* sb, i64 c, const CyLoc* loc);
CY_INLINE void cy_sb_chr(CySB* sb, i64 c, const CyLoc* loc) { /* chr(c) */
  if (CY_LIKELY((u64)c < 128 && sb->len < sb->cap)) sb->p[sb->len++] = (char)c; else cy_sb_chr_slow(sb, c, loc);
}
CY_TEXT(cy_str_num, CY_V(u64, front), CY_V(i64, n), CY_V(i64, v)) /* n < 8 bytes of ASCII (the rest of `front` is 0), then v: "w" + str(v) */
/* Python format-spec mini language; a bad spec raises ValueError */
/* {x:04d}, {x:5}, {x:02x} and {x:8.2f}, whose specification the compiler has read. how: 0 decimal, 1 hexadecimal, 2 with large letters, + 4: zeros in front */
void cy_sb_pad(CySB* sb, u64 v, bool neg, int width, int how);
void cy_sb_fixed(CySB* sb, f64 v, int width, int prec, const CyLoc* loc);
CY_FUNC(void, cy_fmt_i64, CY_V(CySB*, sb), CY_V(i64, v), CY_S(spec), CY_V(const CyLoc*, loc))
CY_FUNC(void, cy_fmt_bool, CY_V(CySB*, sb), CY_V(i64, v), CY_S(spec), CY_V(const CyLoc*, loc))
CY_FUNC(void, cy_fmt_u64, CY_V(CySB*, sb), CY_V(u64, v), CY_S(spec), CY_V(const CyLoc*, loc))
CY_FUNC(void, cy_fmt_f64, CY_V(CySB*, sb), CY_V(f64, v), CY_S(spec), CY_V(const CyLoc*, loc))
CY_FUNC(void, cy_fmt_str, CY_V(CySB*, sb), CY_S(v), CY_S(spec), CY_V(const CyLoc*, loc))
#endif
