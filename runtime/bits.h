/* Numbers as bit patterns, for the module `bits`. In a header, so that loops over them can be vectorised. */
#ifndef CY_BITS_H
#define CY_BITS_H
#include "cypra.h"
#include <string.h>
static inline f32 cyb_f32(u32 x) { f32 r; memcpy(&r, &x, 4); return r; }
static inline f64 cyb_f64(i64 x) { f64 r; memcpy(&r, &x, 8); return r; }
static inline u32 cyb_u32(f32 x) { u32 r; memcpy(&r, &x, 4); return r; }
static inline i64 cyb_i64(f64 x) { i64 r; memcpy(&r, &x, 8); return r; }
static inline u64 cyb_word(i64 x) { return (u64)x; }
static inline i64 cyb_int(u64 x) { return (i64)x; }
/* Numbers inside of a list[u8]; bits.cyp has checked that the bytes are there. cyb_append writes 8 bytes, the ones behind the n that count
   are 0 and stay behind the end of the list. */
#define CYB_AT(b, i) (((const CyListU8*)(b))->data + (i))
static inline u16 cyb_load16(const void* b, i64 i) { u16 r; memcpy(&r, CYB_AT(b, i), 2); return r; }
static inline u32 cyb_load32(const void* b, i64 i) { u32 r; memcpy(&r, CYB_AT(b, i), 4); return r; }
static inline u64 cyb_load64(const void* b, i64 i) { u64 r; memcpy(&r, CYB_AT(b, i), 8); return r; }
/* Of a text of up to 15 bytes (json.cyp has checked that): its bytes 0 to 7 (k = 0) or 8 to 14 as a number, those behind its end are 0 */
static inline u64 cyb_text(CyS s, i64 k) { return k ? s.b & 0x00FFFFFFFFFFFFFFull : s.a; }
/* A text of 1 to 7 bytes and a quote behind it as a number, 0 for any other text; and the bits that these bytes take */
static inline u64 cyb_key(CyS s) { const u64 n = s.b >> 56 & 15; return (i64)s.b < 0 && n - 1 < 7 ? s.a | (u64)34 << 8 * n : 0; }
static inline u64 cyb_key_mask(CyS s) { const u64 n = s.b >> 56 & 15; return ~(u64)0 >> (56 - 8 * n & 63); }
static inline void cyb_store16(void* b, i64 i, u16 x) { memcpy(((CyListU8*)b)->data + i, &x, 2); }
static inline void cyb_store32(void* b, i64 i, u32 x) { memcpy(((CyListU8*)b)->data + i, &x, 4); }
static inline void cyb_store64(void* b, i64 i, u64 x) { memcpy(((CyListU8*)b)->data + i, &x, 8); }
static inline void cyb_append(void* b, u64 x, i64 n) {
  CyListU8* l = (CyListU8*)b;
  i64 len = CY_LEN(l);
  memcpy(l->data + len, &x, 8);
  CY_SET_LEN(l, len + n);
}
static inline void cyb_deep(void) { cy_deep(); }
static inline i64 cyb_show_level(void) { return cy_th.show_depth; }
static inline bool cyb_show_list(const void* l) { return cy_show_enter(l); }
static inline bool cyb_show_dict(const void* d) { return cy_show_enter(d); }
static inline void cyb_show_end(void) { cy_th.show_depth--; }
static inline i64 cyb_low(u64 x) { return x ? __builtin_ctzll(x) : 64; }
static inline i64 cyb_high(u64 x) { return x ? 63 - __builtin_clzll(x) : -1; }
static inline u64 cyb_mul_high(u64 a, u64 b) { return (u64)((unsigned __int128)a * b >> 64); }
static inline u64 cyb_swap(u64 x) { return __builtin_bswap64(x); }

/* ---- Sixteen bytes in one register (Block in bits.cyp), and instructions that only some processors have. bits.cyp says what each function computes.
   One that needs special instructions is only called where cyb_has_... has said yes. cgen/wide.rs compiles the functions of the program that ask once
   more, for processors that have the instructions, and writes 1 for the question there and 0 in the others. */
typedef u64 CybV2 __attribute__((vector_size(16)));
typedef u32 CybV4 __attribute__((vector_size(16)));
typedef u16 CybV8 __attribute__((vector_size(16)));
typedef u8 CybV16 __attribute__((vector_size(16)));
#ifdef __clang__ /* elements of a and b, counted through both, in a new order */
#define CYB_MIX(a, b, ...) __builtin_shufflevector(a, b, __VA_ARGS__)
#else
#define CYB_MIX(a, b, ...) __builtin_shuffle(a, b, (__typeof__(a)){ __VA_ARGS__ })
#endif
static inline CybV2 cyb_load128(const void* b, i64 i) { CybV2 r; memcpy(&r, CYB_AT(b, i), 16); return r; }
static inline void cyb_store128(void* b, i64 i, CybV2 x) { memcpy(((CyListU8*)b)->data + i, &x, 16); }
static inline CybV2 cyb_xor(CybV2 a, CybV2 b) { return a ^ b; }
static inline CybV2 cyb_and(CybV2 a, CybV2 b) { return a & b; }
static inline CybV2 cyb_or(CybV2 a, CybV2 b) { return a | b; }
static inline CybV2 cyb_add16(CybV2 a, CybV2 b) { return (CybV2)((CybV8)a + (CybV8)b); }
static inline CybV2 cyb_add32(CybV2 a, CybV2 b) { return (CybV2)((CybV4)a + (CybV4)b); }
static inline CybV2 cyb_add64(CybV2 a, CybV2 b) { return a + b; }
/* The first and the last eight bytes as eight numbers of 16 bits, and the sums of both halves */
static inline CybV2 cyb_low8(CybV2 a) { return (CybV2)CYB_MIX((CybV16)a, (CybV16){ 0 }, 0, 16, 1, 17, 2, 18, 3, 19, 4, 20, 5, 21, 6, 22, 7, 23); }
static inline CybV2 cyb_high8(CybV2 a) { return (CybV2)CYB_MIX((CybV16)a, (CybV16){ 0 }, 8, 24, 9, 25, 10, 26, 11, 27, 12, 28, 13, 29, 14, 30, 15, 31); }
static inline CybV2 cyb_sum8(CybV2 a) {
#ifdef __x86_64__
  typedef char Bytes __attribute__((vector_size(16)));
  return (CybV2)__builtin_ia32_psadbw128((Bytes)a, (Bytes){ 0 });
#else
  a = (a & 0x00FF00FF00FF00FFull) + (a >> 8 & 0x00FF00FF00FF00FFull);
  a = (a & 0x0000FFFF0000FFFFull) + (a >> 16 & 0x0000FFFF0000FFFFull);
  return (a & 0xFFFFFFFFull) + (a >> 32);
#endif
}
/* Each number shifted, or turned, to the right; bits.cyp has checked n */
static inline CybV2 cyb_shift32(CybV2 a, i64 n) { return (CybV2)((CybV4)a >> (u32)n); }
static inline CybV2 cyb_shift64(CybV2 a, i64 n) { return a >> (u64)n; }
static inline CybV2 cyb_turn32(CybV2 a, i64 n) { return (CybV2)((CybV4)a >> (u32)n | (CybV4)a << (u32)(-n & 31)); }
static inline CybV2 cyb_turn64(CybV2 a, i64 n) { return a >> (u64)n | a << (u64)(-n & 63); }
/* The numbers 1, 2 and 3 of a and the first one of b */
static inline CybV2 cyb_next32(CybV2 a, CybV2 b) { return (CybV2)CYB_MIX((CybV4)a, (CybV4)b, 1, 2, 3, 4); }
/* The bytes of each number in opposite order, and all sixteen: first those of each pair, then the pairs. The oldest processors have instructions for these
   two steps, but none for sixteen bytes in any order: there the C compiler would move them one by one */
static inline CybV8 cyb_swap16(CybV2 a) { return (CybV8)a >> 8 | (CybV8)a << 8; }
static inline CybV2 cyb_swap32(CybV2 a) { const CybV8 b = cyb_swap16(a); return (CybV2)CYB_MIX(b, b, 1, 0, 3, 2, 5, 4, 7, 6); }
static inline CybV2 cyb_swap64(CybV2 a) { const CybV8 b = cyb_swap16(a); return (CybV2)CYB_MIX(b, b, 3, 2, 1, 0, 7, 6, 5, 4); }
static inline CybV2 cyb_swap128(CybV2 a) { const CybV2 b = cyb_swap64(a); return CYB_MIX(b, b, 1, 0); }
#if defined(__x86_64__) && defined(__SHA__)
static inline bool cyb_has_sha(void) { return true; }
#elif defined(__x86_64__) && defined(CY_VERSIONS)
static inline bool cyb_has_sha(void) { return cy_special & CY_HAS_SHA; }
#else
static inline bool cyb_has_sha(void) { return false; }
#endif
#if defined(__x86_64__) && defined(__PCLMUL__)
static inline bool cyb_has_clmul(void) { return true; }
#elif defined(__x86_64__) && defined(CY_VERSIONS)
static inline bool cyb_has_clmul(void) { return cy_special & CY_HAS_CLMUL; }
#else
static inline bool cyb_has_clmul(void) { return false; }
#endif
#if defined(__x86_64__)
typedef int CybI4 __attribute__((vector_size(16)));
typedef long long CybL2 __attribute__((vector_size(16)));
#define CYB_NEEDS(isa) __attribute__((target(isa))) static inline
/* Two rounds: the new x; the old x is the new y. Of w only the lower two numbers count */
CYB_NEEDS("sha,sse4.1,ssse3") CybV2 cyb_sha256_rounds(CybV2 x, CybV2 y, CybV2 w) { return (CybV2)__builtin_ia32_sha256rnds2((CybI4)y, (CybI4)x, (CybI4)w); }
CYB_NEEDS("sha,sse4.1,ssse3") CybV2 cyb_sha256_words(CybV2 a, CybV2 b, CybV2 c, CybV2 d) {
  return (CybV2)__builtin_ia32_sha256msg2((CybI4)((CybV4)__builtin_ia32_sha256msg1((CybI4)a, (CybI4)b) + (CybV4)cyb_next32(c, d)), (CybI4)d);
}
CYB_NEEDS("sha,sse4.1,ssse3") CybV2 cyb_sha1_e(CybV2 before, CybV2 w) { return (CybV2)__builtin_ia32_sha1nexte((CybI4)before, (CybI4)w); }
CYB_NEEDS("sha,sse4.1,ssse3") CybV2 cyb_sha1_rounds(CybV2 s, CybV2 w, i64 kind) {
  const CybI4 a = (CybI4)s, e = (CybI4)w; /* the kind is a part of the instruction */
  return (CybV2)(kind == 0 ? __builtin_ia32_sha1rnds4(a, e, 0) : kind == 1 ? __builtin_ia32_sha1rnds4(a, e, 1) : kind == 2 ? __builtin_ia32_sha1rnds4(a, e, 2) : __builtin_ia32_sha1rnds4(a, e, 3));
}
CYB_NEEDS("sha,sse4.1,ssse3") CybV2 cyb_sha1_words(CybV2 a, CybV2 b, CybV2 c, CybV2 d) {
  return (CybV2)__builtin_ia32_sha1msg2((CybI4)((CybV2)__builtin_ia32_sha1msg1((CybI4)a, (CybI4)b) ^ c), (CybI4)d);
}
CYB_NEEDS("pclmul,sse4.1,ssse3") CybV2 cyb_clmul_low(CybV2 a, CybV2 b) { return (CybV2)__builtin_ia32_pclmulqdq128((CybL2)a, (CybL2)b, 0x00); }
CYB_NEEDS("pclmul,sse4.1,ssse3") CybV2 cyb_clmul_high(CybV2 a, CybV2 b) { return (CybV2)__builtin_ia32_pclmulqdq128((CybL2)a, (CybL2)b, 0x11); }
#else /* never called, cyb_has_... says no */
static inline CybV2 cyb_sha256_rounds(CybV2 x, CybV2 y, CybV2 w) { __builtin_unreachable(); }
static inline CybV2 cyb_sha256_words(CybV2 a, CybV2 b, CybV2 c, CybV2 d) { __builtin_unreachable(); }
static inline CybV2 cyb_sha1_e(CybV2 before, CybV2 w) { __builtin_unreachable(); }
static inline CybV2 cyb_sha1_rounds(CybV2 s, CybV2 w, i64 kind) { __builtin_unreachable(); }
static inline CybV2 cyb_sha1_words(CybV2 a, CybV2 b, CybV2 c, CybV2 d) { __builtin_unreachable(); }
static inline CybV2 cyb_clmul_low(CybV2 a, CybV2 b) { __builtin_unreachable(); }
static inline CybV2 cyb_clmul_high(CybV2 a, CybV2 b) { __builtin_unreachable(); }
#endif

static inline f32 cyb_half(u16 h) { /* IEEE half precision, also subnormal, infinite and NaN */
#ifdef __FLT16_MAX__
  _Float16 r; memcpy(&r, &h, 2); return (f32)r;
#else
  u32 s = (u32)(h & 0x8000) << 16, e = h >> 10 & 31, m = h & 1023;
  if (e == 31) return cyb_f32(s | 0x7F800000 | m << 13);
  if (e) return cyb_f32(s | (e + 112) << 23 | m << 13);
  f32 r = (f32)m * 5.9604644775390625e-8f;
  return s ? -r : r;
#endif
}
#endif
