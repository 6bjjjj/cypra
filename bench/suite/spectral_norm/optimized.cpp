// Spectral norm, tuned by hand: the same power method with A(i, j) = 1 / d(i, j) computed exactly (one IEEE division per entry,
// no reciprocal estimates), but:
//  - four entries per instruction (AVX: four-wide division is as fast per element as eight-wide on this CPU, and the divider is the bottleneck);
//  - d(i, j) = (i + j)(i + j + 1)/2 + i + 1 is built in doubles (all values are integers below 2^53, so it is exact), no int->double conversion;
//  - four independent accumulators per row, fused multiply-add; flat arrays, no allocation inside the iterations.
// Only the order of the additions in each row differs from the plain version; the printed digits are the same.
#include <immintrin.h>

#include <cmath>
#include <cstdio>
#include <vector>

namespace {

constexpr int kN = 3000;

inline double hsum(__m256d v) {
    const __m128d s = _mm_add_pd(_mm256_castpd256_pd128(v), _mm256_extractf128_pd(v, 1));
    return _mm_cvtsd_f64(_mm_add_sd(s, _mm_unpackhi_pd(s, s)));
}

// out[i] = sum_j A(i, j) * u[j]          (kTransposed = false), d = T(i + j) + i + 1
// out[i] = sum_j A(j, i) * u[j]          (kTransposed = true),  d = T(i + j) + j + 1
template <bool kTransposed>
void times(const double* __restrict u, double* __restrict out, int n) {
    const __m256d half = _mm256_set1_pd(0.5), one = _mm256_set1_pd(1.0), four = _mm256_set1_pd(4.0);
    const __m256d lane = _mm256_setr_pd(0.0, 1.0, 2.0, 3.0);
    for (int i = 0; i < n; ++i) {
        __m256d acc0 = _mm256_setzero_pd(), acc1 = acc0, acc2 = acc0, acc3 = acc0;
        __m256d s = _mm256_add_pd(_mm256_set1_pd(double(i)), lane);                        // i + j
        __m256d c = kTransposed ? _mm256_add_pd(lane, one) : _mm256_set1_pd(double(i + 1));  // j + 1 or i + 1
        auto entry = [&](__m256d sv, __m256d cv) {
            const __m256d d = _mm256_add_pd(_mm256_mul_pd(_mm256_mul_pd(sv, _mm256_add_pd(sv, one)), half), cv);
            return _mm256_div_pd(one, d);
        };
        int j = 0;
        for (; j + 16 <= n; j += 16) {
            const __m256d s1 = _mm256_add_pd(s, four), s2 = _mm256_add_pd(s1, four), s3 = _mm256_add_pd(s2, four);
            __m256d c1 = c, c2 = c, c3 = c;
            if (kTransposed) {
                c1 = _mm256_add_pd(c, four);
                c2 = _mm256_add_pd(c1, four);
                c3 = _mm256_add_pd(c2, four);
            }
            acc0 = _mm256_fmadd_pd(entry(s, c), _mm256_loadu_pd(u + j), acc0);
            acc1 = _mm256_fmadd_pd(entry(s1, c1), _mm256_loadu_pd(u + j + 4), acc1);
            acc2 = _mm256_fmadd_pd(entry(s2, c2), _mm256_loadu_pd(u + j + 8), acc2);
            acc3 = _mm256_fmadd_pd(entry(s3, c3), _mm256_loadu_pd(u + j + 12), acc3);
            s = _mm256_add_pd(s3, four);
            if (kTransposed) c = _mm256_add_pd(c3, four);
        }
        for (; j + 4 <= n; j += 4) {
            acc0 = _mm256_fmadd_pd(entry(s, c), _mm256_loadu_pd(u + j), acc0);
            s = _mm256_add_pd(s, four);
            if (kTransposed) c = _mm256_add_pd(c, four);
        }
        double total = hsum(_mm256_add_pd(_mm256_add_pd(acc0, acc1), _mm256_add_pd(acc2, acc3)));
        for (; j < n; ++j) {
            const double sj = i + j;
            total += 1.0 / (sj * (sj + 1) * 0.5 + (kTransposed ? j + 1 : i + 1)) * u[j];
        }
        out[i] = total;
    }
}

}  // namespace

int main() {
    std::vector<double> u(kN, 1.0), v(kN), tmp(kN);
    for (int iter = 0; iter < 10; ++iter) {
        times<false>(u.data(), tmp.data(), kN);
        times<true>(tmp.data(), v.data(), kN);
        times<false>(v.data(), tmp.data(), kN);
        times<true>(tmp.data(), u.data(), kN);
    }
    double vbv = 0.0, vv = 0.0;
    for (int i = 0; i < kN; ++i) {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    std::printf("%.9f\n", std::sqrt(vbv / vv));
}
