/* Base64 with vectors of 32 bytes, for binascii.cyp. The method is that of Wojciech Mula and Daniel Lemire, "Faster Base64 Encoding and Decoding
   using AVX2 Instructions". Both functions append whole groups to `out` as long as the memory that it has suffices, and return how much of d they
   have used: nothing on a processor without AVX2, and nothing of the rest that is too short. The loops in Cypra do what is left, and find out what is
   wrong with a text where the decoder stops. */
#ifndef CYPRA_B64_H
#define CYPRA_B64_H
#include "cypra.h"
#if defined(__x86_64__) && defined(__GNUC__)
#include <immintrin.h>
#if defined(_WIN32) && !defined(__clang__) && !defined(CY_PLAIN_MOVES)
#define CY_PLAIN_MOVES
/* see simd.h */
__asm__(".macro vmovaps a:vararg\n vmovups \\a\n.endm\n.macro vmovapd a:vararg\n vmovupd \\a\n.endm\n.macro vmovdqa a:vararg\n vmovdqu \\a\n.endm\n"
        ".macro vmovdqa32 a:vararg\n vmovdqu32 \\a\n.endm\n.macro vmovdqa64 a:vararg\n vmovdqu64 \\a\n.endm");
#endif
#define CYC_WIDE static __attribute__((target("avx2"), noinline, unused))
#define CYC_TWICE(...) _mm256_setr_epi8(__VA_ARGS__, __VA_ARGS__)

CYC_WIDE i64 cyc_encode_32(const u8* s, i64 n, u8* o, u8 c62, u8 c63) {
  const __m256i order = CYC_TWICE(1, 0, 2, 1, 4, 3, 5, 4, 7, 6, 8, 7, 10, 9, 11, 10);
  /* what turns 6 bits into a character: 26..51, one entry for each digit, the last two, 0..25 */
  const __m256i shift = CYC_TWICE(71, -4, -4, -4, -4, -4, -4, -4, -4, -4, -4, (char)(c62 - 62), (char)(c63 - 63), 65, 0, 0);
  i64 i = 0;
  for (; n - i >= 28; i += 24, o += 32) { /* reads 28 bytes and uses 24 */
    __m256i x = _mm256_inserti128_si256(_mm256_castsi128_si256(_mm_loadu_si128((const __m128i*)(s + i))), _mm_loadu_si128((const __m128i*)(s + i + 12)), 1);
    x = _mm256_shuffle_epi8(x, order);
    x = _mm256_or_si256(_mm256_mulhi_epu16(_mm256_and_si256(x, _mm256_set1_epi32(0x0fc0fc00)), _mm256_set1_epi32(0x04000040)),
                        _mm256_mullo_epi16(_mm256_and_si256(x, _mm256_set1_epi32(0x003f03f0)), _mm256_set1_epi32(0x01000010)));
    /* 0..25 -> 13, 26..51 -> 0, 52..63 -> 1..12 */
    __m256i k = _mm256_or_si256(_mm256_subs_epu8(x, _mm256_set1_epi8(51)), _mm256_and_si256(_mm256_cmpgt_epi8(_mm256_set1_epi8(26), x), _mm256_set1_epi8(13)));
    _mm256_storeu_si256((__m256i*)o, _mm256_add_epi8(x, _mm256_shuffle_epi8(shift, k)));
  }
  return i;
}
CYC_WIDE i64 cyc_decode_32(const u8* s, i64 n, u8* o, i64 room) {
  /* A character is in the alphabet when the entries of its two halves have no bit in common. */
  const __m256i low = CYC_TWICE(21, 17, 17, 17, 17, 17, 17, 17, 17, 17, 19, 26, 27, 27, 27, 26);
  const __m256i high = CYC_TWICE(16, 16, 1, 2, 4, 8, 4, 8, 16, 16, 16, 16, 16, 16, 16, 16);
  const __m256i shift = CYC_TWICE(0, 16, 19, 4, -65, -65, -71, -71, 0, 0, 0, 0, 0, 0, 0, 0);
  const __m256i pack = CYC_TWICE(2, 1, 0, 6, 5, 4, 10, 9, 8, 14, 13, 12, -1, -1, -1, -1), slash = _mm256_set1_epi8(47);
  i64 i = 0;
  for (; n - i >= 32 && room >= 32; i += 32, o += 24, room -= 24) { /* writes 32 bytes, of which 24 count */
    __m256i x = _mm256_loadu_si256((const __m256i*)(s + i)), h = _mm256_and_si256(_mm256_srli_epi32(x, 4), slash);
    if (!_mm256_testz_si256(_mm256_shuffle_epi8(low, _mm256_and_si256(x, slash)), _mm256_shuffle_epi8(high, h))) break;
    x = _mm256_add_epi8(x, _mm256_shuffle_epi8(shift, _mm256_add_epi8(_mm256_cmpeq_epi8(x, slash), h)));
    x = _mm256_madd_epi16(_mm256_maddubs_epi16(x, _mm256_set1_epi32(0x01400140)), _mm256_set1_epi32(0x00011000));
    _mm256_storeu_si256((__m256i*)o, _mm256_permutevar8x32_epi32(_mm256_shuffle_epi8(x, pack), _mm256_setr_epi32(0, 1, 2, 4, 5, 6, 7, 7)));
  }
  return i;
}
#define CYC_HAS (__builtin_cpu_supports("avx2"))
#else
#define CYC_HAS 0
#define cyc_encode_32(s, n, o, c62, c63) 0
#define cyc_decode_32(s, n, o, room) 0
#endif
static inline i64 cyc_encode(const void* d_, void* out_, u8 c62, u8 c63) {
  const CyListU8* d = d_;
  CyListU8* out = out_;
  i64 n = CY_LEN(d), len = CY_LEN(out), room = (CY_CAP(out) - len) / 4 * 3; /* so many bytes have room as text */
  if (n > room) n = room;
  if (n < 28 || !CYC_HAS) return 0;
  i64 k = cyc_encode_32(d->data, n, out->data + len, c62, c63);
  CY_SET_LEN(out, len + k / 3 * 4);
  return k;
}
static inline i64 cyc_decode(const void* d_, i64 i, void* out_) {
  const CyListU8* d = d_;
  CyListU8* out = out_;
  i64 n = CY_LEN(d) - i, len = CY_LEN(out);
  if (n < 32 || !CYC_HAS) return 0;
  i64 k = cyc_decode_32(d->data + i, n, out->data + len, CY_CAP(out) - len);
  CY_SET_LEN(out, len + k / 4 * 3);
  return k;
}
#endif
