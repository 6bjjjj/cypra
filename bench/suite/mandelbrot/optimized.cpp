// Mandelbrot, tuned by hand: the same iteration with the same arithmetic as the plain version (bit-identical pixels), but:
//  - eight pixels per AVX-512 vector, which is exactly one output byte: the escape flags of a vector are the byte's bits
//    (the lanes hold the pixels right to left, so flag bit 7 is the leftmost pixel as in PBM);
//  - kGroup vectors are iterated together to hide the latency of the multiply/add chain;
//  - a lane that has escaped keeps iterating (its values only grow, then turn into inf/NaN, which compare false) but its flag is kept,
//    so the result is "never had |z|^2 > 4 in 50 iterations", exactly the plain loop's test; the group stops early once all its lanes escaped;
//  - the real parts of the pixel coordinates are computed once, not per row.
// Built with -ffp-contract=off: a fused multiply-add would round differently and change pixels on the border of the set.
#include <immintrin.h>

#include <cstdint>
#include <cstdio>
#include <vector>

namespace {

constexpr int kSize = 3500;
constexpr int kMaxIter = 50;
constexpr int kGroup = 4;       // vectors (bytes) iterated together
constexpr int kCheckEvery = 5;  // iterations between tests whether the whole group escaped

struct Result {
    long long inside = 0;
    std::uint32_t checksum = 0;
};

Result mandelbrot(int size) {
    const int bytes_per_row = (size + 7) / 8;
    const int padded = (bytes_per_row + kGroup - 1) / kGroup * kGroup;
    std::vector<double> crs(static_cast<std::size_t>(padded) * 8);
    for (int k = 0; k < padded; ++k) {
        for (int lane = 0; lane < 8; ++lane) {
            const int x = 8 * k + 7 - lane;  // pixels past the end of the row are computed too; their bits are dropped below
            crs[8 * k + lane] = 2.0 * x / size - 1.5;
        }
    }
    const int tail_bits = size % 8;
    const unsigned last_mask = tail_bits ? (0xFFu << (8 - tail_bits)) & 0xFFu : 0xFFu;
    std::vector<std::uint8_t> row(padded);

    const __m512d four = _mm512_set1_pd(4.0);
    Result res;
    for (int y = 0; y < size; ++y) {
        const __m512d ci = _mm512_set1_pd(2.0 * y / size - 1.0);
        for (int k = 0; k < padded; k += kGroup) {
            __m512d cr[kGroup], zr[kGroup], zi[kGroup], tr[kGroup], ti[kGroup];
            __mmask8 escaped[kGroup];
            for (int g = 0; g < kGroup; ++g) {
                cr[g] = _mm512_loadu_pd(&crs[8 * (k + g)]);
                zr[g] = zi[g] = tr[g] = ti[g] = _mm512_setzero_pd();
                escaped[g] = 0;
            }
            for (int it = 0; it < kMaxIter; it += kCheckEvery) {
                for (int step = 0; step < kCheckEvery; ++step) {
                    for (int g = 0; g < kGroup; ++g) {
                        zi[g] = _mm512_add_pd(_mm512_mul_pd(_mm512_add_pd(zr[g], zr[g]), zi[g]), ci);  // 2.0 * zr * zi + ci
                        zr[g] = _mm512_add_pd(_mm512_sub_pd(tr[g], ti[g]), cr[g]);                    // tr - ti + cr
                        tr[g] = _mm512_mul_pd(zr[g], zr[g]);
                        ti[g] = _mm512_mul_pd(zi[g], zi[g]);
                        escaped[g] |= _mm512_cmp_pd_mask(_mm512_add_pd(tr[g], ti[g]), four, _CMP_GT_OQ);
                    }
                }
                unsigned all = 0xFF;
                for (int g = 0; g < kGroup; ++g) all &= escaped[g];
                if (all == 0xFF) break;
            }
            for (int g = 0; g < kGroup; ++g) row[k + g] = static_cast<std::uint8_t>(~escaped[g]);
        }
        row[bytes_per_row - 1] &= last_mask;
        for (int k = 0; k < bytes_per_row; ++k) {
            res.inside += __builtin_popcount(row[k]);
            res.checksum = res.checksum * 31 + row[k];
        }
    }
    return res;
}

}  // namespace

int main() {
    const Result res = mandelbrot(kSize);
    std::printf("%dx%d: %lld points inside\n", kSize, kSize, res.inside);
    std::printf("checksum %u\n", res.checksum);
}
