// matmul, optimized C++: the same chain of products and the same output, tuned without limits (one thread).
//  * c = a * b is computed as a packed matrix product: b is copied into panels of 16 columns, a into panels of 8 rows (once:
//    a never changes), and a micro-kernel keeps an 8 x 16 block of c in 16 AVX-512 registers while it walks along k with
//    fused multiply-adds. k is split into two blocks of 200 so that a panel of b stays in the L1 cache.
//  * Every number is a small integer, so every sum is exact whatever the order and the result is the same as the one of the
//    plain loop.
//  * No allocation inside the rounds; x % 7 for these integer-valued floats is x - 7 * floor(x / 7), exact and vectorised.
#include <immintrin.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

constexpr int N = 400, MR = 8, NR = 16, KC = 200, ROUNDS = 200;
static_assert(N % MR == 0 && N % NR == 0 && N % KC == 0, "the blocks divide n");

alignas(64) static double a[N * N], b[N * N], c[N * N];
alignas(64) static double a_packed[N * N];  // [row panel][k][MR]
alignas(64) static double b_packed[N * N];  // [column panel][k][NR]

static void pack_a() {
    for (int p = 0; p < N / MR; ++p)
        for (int k = 0; k < N; ++k)
            for (int r = 0; r < MR; ++r) a_packed[(p * N + k) * MR + r] = a[(p * MR + r) * N + k];
}

static void pack_b() {
    for (int p = 0; p < N / NR; ++p)
        for (int k = 0; k < N; ++k) std::memcpy(&b_packed[(p * N + k) * NR], &b[k * N + p * NR], NR * sizeof(double));
}

// c[8 x 16 block] (+)= a panel (8 x kc) * b panel (kc x 16)
template <bool ACCUMULATE>
static inline void kernel(const double* __restrict ap, const double* __restrict bp, double* __restrict cp, int kc) {
    __m512d c00 = _mm512_setzero_pd(), c01 = _mm512_setzero_pd(), c10 = _mm512_setzero_pd(), c11 = _mm512_setzero_pd();
    __m512d c20 = _mm512_setzero_pd(), c21 = _mm512_setzero_pd(), c30 = _mm512_setzero_pd(), c31 = _mm512_setzero_pd();
    __m512d c40 = _mm512_setzero_pd(), c41 = _mm512_setzero_pd(), c50 = _mm512_setzero_pd(), c51 = _mm512_setzero_pd();
    __m512d c60 = _mm512_setzero_pd(), c61 = _mm512_setzero_pd(), c70 = _mm512_setzero_pd(), c71 = _mm512_setzero_pd();
    for (int k = 0; k < kc; ++k) {
        const __m512d b0 = _mm512_load_pd(bp + k * NR), b1 = _mm512_load_pd(bp + k * NR + 8);
        const double* ak = ap + k * MR;
        __m512d x;
        x = _mm512_set1_pd(ak[0]); c00 = _mm512_fmadd_pd(x, b0, c00); c01 = _mm512_fmadd_pd(x, b1, c01);
        x = _mm512_set1_pd(ak[1]); c10 = _mm512_fmadd_pd(x, b0, c10); c11 = _mm512_fmadd_pd(x, b1, c11);
        x = _mm512_set1_pd(ak[2]); c20 = _mm512_fmadd_pd(x, b0, c20); c21 = _mm512_fmadd_pd(x, b1, c21);
        x = _mm512_set1_pd(ak[3]); c30 = _mm512_fmadd_pd(x, b0, c30); c31 = _mm512_fmadd_pd(x, b1, c31);
        x = _mm512_set1_pd(ak[4]); c40 = _mm512_fmadd_pd(x, b0, c40); c41 = _mm512_fmadd_pd(x, b1, c41);
        x = _mm512_set1_pd(ak[5]); c50 = _mm512_fmadd_pd(x, b0, c50); c51 = _mm512_fmadd_pd(x, b1, c51);
        x = _mm512_set1_pd(ak[6]); c60 = _mm512_fmadd_pd(x, b0, c60); c61 = _mm512_fmadd_pd(x, b1, c61);
        x = _mm512_set1_pd(ak[7]); c70 = _mm512_fmadd_pd(x, b0, c70); c71 = _mm512_fmadd_pd(x, b1, c71);
    }
    const __m512d rows[MR][2] = {{c00, c01}, {c10, c11}, {c20, c21}, {c30, c31}, {c40, c41}, {c50, c51}, {c60, c61}, {c70, c71}};
    for (int r = 0; r < MR; ++r) {
        double* row = cp + r * N;
        if (ACCUMULATE) {
            _mm512_storeu_pd(row, _mm512_add_pd(_mm512_loadu_pd(row), rows[r][0]));
            _mm512_storeu_pd(row + 8, _mm512_add_pd(_mm512_loadu_pd(row + 8), rows[r][1]));
        } else {
            _mm512_storeu_pd(row, rows[r][0]);
            _mm512_storeu_pd(row + 8, rows[r][1]);
        }
    }
}

static void multiply() {  // c = a * b
    pack_b();
    for (int k0 = 0; k0 < N; k0 += KC)
        for (int jp = 0; jp < N / NR; ++jp) {
            const double* bp = &b_packed[(jp * N + k0) * NR];
            for (int ip = 0; ip < N / MR; ++ip) {
                const double* ap = &a_packed[(ip * N + k0) * MR];
                double* cp = &c[ip * MR * N + jp * NR];
                if (k0 == 0) kernel<false>(ap, bp, cp, KC);
                else kernel<true>(ap, bp, cp, KC);
            }
        }
}

int main() {
    for (int i = 0; i < N; ++i)
        for (int j = 0; j < N; ++j) {
            a[i * N + j] = (i * 7 + j * 3) % 11 - 5;
            b[i * N + j] = (i * 2 + j * 5) % 13 - 6;
        }
    pack_a();
    double trace = 0.0, corner = 0.0;
    for (int r = 0; r < ROUNDS; ++r) {
        multiply();
        double diagonal = 0.0;
        for (int i = 0; i < N; ++i) diagonal += c[i * N + i];
        trace += diagonal;
        corner += c[(r * 7919) % (N * N)];
        for (int i = 0; i < N * N; ++i) b[i] = c[i] - 7.0 * std::floor(c[i] / 7.0) - 3.0;
    }
    double sum_b = 0.0;
    for (int i = 0; i < N * N; ++i) sum_b += b[i];
    std::printf("trace=%.1f corner=%.1f b0=%.1f sum_b=%.1f\n", trace, corner, b[0], sum_b);
}
