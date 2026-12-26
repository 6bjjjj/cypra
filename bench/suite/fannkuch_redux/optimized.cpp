// Fannkuch-redux, tuned by hand: the same permutations in the same order and the same flips as the plain version, but
// a permutation lives in 16 bytes of a vector register (one byte per element, n <= 16), and kGroups x 4 consecutive permutations
// are flipped at the same time, four in the 128-bit lanes of each AVX-512 register:
//  - a flip of the first k + 1 elements is one byte shuffle; its mask is computed from the register itself (broadcast byte 0 = k
//    inside each lane, then byte i takes k - i for i <= k and i otherwise), so the flip chain never touches memory;
//  - for k = 0 that mask is the identity, so a permutation that is done simply stays as it is while the others continue,
//    and its flip counter (byte 0 of its lane) only counts the rounds in which its k was not 0;
//  - the groups are independent chains, interleaved to hide the latency of the shuffles, and the loop ends when all have 0 in
//    front: one mispredicted branch per 4 * kGroups permutations instead of one per permutation;
//  - the rotation that produces the next permutation is one shuffle with a mask from a small table; no allocation, no bounds checks.
// Every group starts at a permutation index divisible by four (n! is divisible by four for n >= 4), so the checksum signs are +-+-.
#include <immintrin.h>

#include <cstdint>
#include <cstdio>

namespace {

constexpr int kN = 10;
constexpr int kGroups = 3;

struct Result {
    int checksum;
    int max_flips;
};

class Permutations {
public:
    explicit Permutations(int n) : n_(n), r_(n) {
        for (int r = 0; r < 16; ++r) {
            for (int i = 0; i < 16; ++i) rot_[r][i] = static_cast<std::uint8_t>(i < r ? i + 1 : (i == r ? 0 : i));
        }
        perm1_ = _mm_setr_epi8(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15);
    }
    bool done() const { return done_; }
    // The current permutation; then moves on to the next one (the same steps as the plain loop).
    __m128i next() {
        while (r_ != 1) {
            count_[r_ - 1] = r_;
            --r_;
        }
        const __m128i cur = perm1_;
        while (true) {
            if (r_ == n_) {
                done_ = true;
                break;
            }
            perm1_ = _mm_shuffle_epi8(perm1_, _mm_load_si128(reinterpret_cast<const __m128i*>(rot_[r_])));
            if (--count_[r_] > 0) break;
            ++r_;
        }
        return cur;
    }
    // Four consecutive permutations in the four lanes; all zero (a permutation that needs no flip and counts 0) after the end.
    __m512i next4() {
        if (done_) return _mm512_setzero_si512();
        const __m128i p0 = next(), p1 = next(), p2 = next(), p3 = next();
        const __m512i v = _mm512_inserti32x4(_mm512_castsi128_si512(p0), p1, 1);
        return _mm512_inserti32x4(_mm512_inserti32x4(v, p2, 2), p3, 3);
    }

private:
    alignas(16) std::uint8_t rot_[16][16];  // rot_[r]: rotate bytes 0..r left by one place
    __m128i perm1_;
    int count_[16] = {};
    int n_, r_;
    bool done_ = false;
};

Result fannkuch(int n) {
    const __m512i iota = _mm512_broadcast_i32x4(_mm_setr_epi8(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15));
    const __m512i zero = _mm512_setzero_si512();
    const __m512i one = _mm512_set1_epi8(1);
    const __m512i front = _mm512_broadcast_i32x4(_mm_setr_epi8(-1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    Permutations gen(n);
    int checksum = 0, max_flips = 0;
    while (!gen.done()) {
        __m512i perm[kGroups], k[kGroups], flips[kGroups];
        __mmask64 busy[kGroups];
        __mmask64 any = 0;
        for (int g = 0; g < kGroups; ++g) {
            perm[g] = gen.next4();
            flips[g] = zero;
            k[g] = _mm512_shuffle_epi8(perm[g], zero);        // every byte of a lane = its perm[0]
            busy[g] = _mm512_test_epi8_mask(k[g], front);     // byte 0 of the lanes whose perm[0] != 0
            any |= busy[g];
        }
        while (any) {
            any = 0;
            for (int g = 0; g < kGroups; ++g) {
                const __m512i mask = _mm512_mask_blend_epi8(_mm512_cmpgt_epi8_mask(iota, k[g]), _mm512_sub_epi8(k[g], iota), iota);
                perm[g] = _mm512_shuffle_epi8(perm[g], mask);
                flips[g] = _mm512_mask_add_epi8(flips[g], busy[g], flips[g], one);
                k[g] = _mm512_shuffle_epi8(perm[g], zero);
                busy[g] = _mm512_test_epi8_mask(k[g], front);
                any |= busy[g];
            }
        }
        for (int g = 0; g < kGroups; ++g) {
            int f[4];
            f[0] = _mm_cvtsi128_si32(_mm512_castsi512_si128(flips[g])) & 0xFF;
            f[1] = _mm_cvtsi128_si32(_mm512_extracti32x4_epi32(flips[g], 1)) & 0xFF;
            f[2] = _mm_cvtsi128_si32(_mm512_extracti32x4_epi32(flips[g], 2)) & 0xFF;
            f[3] = _mm_cvtsi128_si32(_mm512_extracti32x4_epi32(flips[g], 3)) & 0xFF;
            checksum += f[0] - f[1] + f[2] - f[3];
            for (int t = 0; t < 4; ++t) {
                if (f[t] > max_flips) max_flips = f[t];
            }
        }
    }
    return {checksum, max_flips};
}

}  // namespace

int main() {
    const Result res = fannkuch(kN);
    std::printf("%d\nPfannkuchen(%d) = %d\n", res.checksum, kN, res.max_flips);
}
