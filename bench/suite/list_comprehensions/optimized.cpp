// list_comprehensions, optimized C++: the lists that ordinary.cpp builds are built here too, in the same order and with the same
// numbers, and the counts, sums and maxima are taken from those lists; tuned without limits otherwise.
//  * A list is a flat array of 32-bit numbers (doubles for the floats) with room for the most numbers it can ever hold, made
//    once and reused by every step: building a list is writing its numbers one after the other, nothing is allocated in a step.
//  * Maps are plain loops that vectorise; a filter packs the kept numbers of 16 (or 8 doubles) at a time to the front of an
//    AVX-512 vector, stores the whole vector and moves the end on by their number, with no branch per number.
//  * As in ordinary.cpp, the rows shifted[i:i + 1000] are views into shifted (one after the other, so the flattening
//    comprehension reads shifted from left to right), the steps are taken between neighbours of shifted, and
//    len([x for x in big if x > mean]) is a count.
//  * The floats v / 1024 (v < 2^20) are stored as 32-bit floats: each of them is exactly representable there, so every
//    comparison gives what it gives with doubles, at half the memory traffic.
//  * sum(big) adds the numbers of big as doubles in eight lanes: every number is a multiple of 1/1024 below 1000 and there are
//    fewer than 2^22 of them, so every partial sum is exact and the order cannot change the result.
//  * Python's % and // equal C's here: every number is >= 0.
#include <immintrin.h>

#include <climits>
#include <cstdint>
#include <cstdio>
#include <cstring>

constexpr int N = 3000000;
constexpr int ROW = 1000;
constexpr int ROWS = (N + ROW - 1) / ROW;

alignas(64) static int32_t values[N];
alignas(64) static int32_t shifted[N + 16], evens[N + 16], odds[N + 16], halves[N + 16], steps[N + 16];
alignas(64) static int32_t hits[N + 16], flat[N + 16], small[N + 16];
alignas(64) static float scaled[N + 16], big[N + 16];
static int32_t peaks[ROWS];

// [v for v in in[0:n] if keep(v)] written to out; returns its length
template <class Keep>
static int filter(const int32_t* in, int n, int32_t* out, Keep keep) {
    int m = 0;
    for (int i = 0; i < n; i += 16) {
        const __mmask16 live = n - i >= 16 ? 0xFFFF : static_cast<__mmask16>((1u << (n - i)) - 1);
        const __m512i v = _mm512_maskz_loadu_epi32(live, in + i);
        const __mmask16 k = keep(v) & live;
        _mm512_storeu_si512(out + m, _mm512_maskz_compress_epi32(k, v));
        m += __builtin_popcount(k);
    }
    return m;
}
template <class Keep>
static int filter(const float* in, int n, float* out, Keep keep) {
    int m = 0;
    for (int i = 0; i < n; i += 16) {
        const __mmask16 live = n - i >= 16 ? 0xFFFF : static_cast<__mmask16>((1u << (n - i)) - 1);
        const __m512 v = _mm512_maskz_loadu_ps(live, in + i);
        const __mmask16 k = keep(v) & live;
        _mm512_storeu_ps(out + m, _mm512_maskz_compress_ps(k, v));
        m += __builtin_popcount(k);
    }
    return m;
}

static double exact_sum(const float* x, int n) {  // see the note above: exact, so the same as adding from left to right
    __m512d s = _mm512_setzero_pd(), t = _mm512_setzero_pd();
    int i = 0;
    for (; i + 16 <= n; i += 16) {
        const __m512 v = _mm512_loadu_ps(x + i);
        s = _mm512_add_pd(s, _mm512_cvtps_pd(_mm512_castps512_ps256(v)));
        t = _mm512_add_pd(t, _mm512_cvtps_pd(_mm256_castpd_ps(_mm512_extractf64x4_pd(_mm512_castps_pd(v), 1))));
    }
    double total = _mm512_reduce_add_pd(_mm512_add_pd(s, t));
    for (; i < n; ++i) total += x[i];
    return total;
}

int main() {
    std::int64_t seed = 2024;
    for (int i = 0; i < N; ++i) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        values[i] = static_cast<int32_t>((seed >> 8) % 1000000);
    }
    const __m512i one = _mm512_set1_epi32(1);
    for (int step = 0; step < 8; ++step) {
        const int32_t mul = 2 * step + 3;
        // shifted = [(v * (2 * step + 3) + step) % 1_000_000 for v in values]: the product fits into 32 bits
        for (int i = 0; i < N; ++i) shifted[i] = static_cast<int32_t>(static_cast<uint32_t>(values[i] * mul + step) % 1000000u);
        const int n_evens = filter(shifted, N, evens, [&](__m512i v) { return _mm512_testn_epi32_mask(v, one); });
        const int n_odds = filter(shifted, N, odds, [&](__m512i v) { return _mm512_test_epi32_mask(v, one); });
        for (int i = 0; i < n_evens; ++i) halves[i] = evens[i] >> 1;
        std::int64_t square_sum = 0;
        for (int i = 0; i < n_odds; ++i) square_sum += static_cast<std::int64_t>(odds[i]) * odds[i];
        for (int i = 0; i < N; ++i) scaled[i] = static_cast<float>(shifted[i]) / 1024.0f;  // exact
        const int n_big = filter(scaled, N, big, [](__m512 x) { return _mm512_cmp_ps_mask(x, _mm512_set1_ps(500.0f), _CMP_GT_OQ); });
        const double mean = exact_sum(big, n_big) / n_big;
        // len([x for x in big if x > mean]), x a float and mean a double: compared as doubles, eight and eight
        const __m512d m8 = _mm512_set1_pd(mean);
        int above = 0, i = 0;
        for (; i + 16 <= n_big; i += 16) {
            const __m512 x = _mm512_loadu_ps(big + i);
            above += __builtin_popcount(_mm512_cmp_pd_mask(_mm512_cvtps_pd(_mm512_castps512_ps256(x)), m8, _CMP_GT_OQ));
            above += __builtin_popcount(_mm512_cmp_pd_mask(_mm512_cvtps_pd(_mm256_castpd_ps(_mm512_extractf64x4_pd(_mm512_castps_pd(x), 1))), m8, _CMP_GT_OQ));
        }
        for (; i < n_big; ++i) above += big[i] > mean;
        // steps = [b - a for a, b in zip(shifted, shifted[1:])]
        for (int i = 0; i < N - 1; ++i) steps[i] = shifted[i + 1] - shifted[i];
        std::int64_t rises = 0;
        int32_t jump = INT32_MIN;
        for (int i = 0; i < N - 1; ++i) {
            rises += steps[i] > 0;
            jump = steps[i] > jump ? steps[i] : jump;
        }
        // hits = [i for i, v in enumerate(shifted) if v % 99_991 == step]
        int n_hits = 0;
        for (int i = 0; i < N; ++i) {
            hits[n_hits] = i;
            n_hits += static_cast<uint32_t>(shifted[i]) % 99991u == static_cast<uint32_t>(step);
        }
        // rows = [shifted[i:i + 1000] for i in range(0, len(shifted), 1000)]; peaks = [max(row) for row in rows]
        std::int64_t peak_sum = 0;
        for (int r = 0; r < ROWS; ++r) {
            const int32_t* row = shifted + r * ROW;
            const int len = N - r * ROW < ROW ? N - r * ROW : ROW;
            int32_t peak = INT32_MIN;
            for (int i = 0; i < len; ++i) peak = row[i] > peak ? row[i] : peak;
            peaks[r] = peak;
        }
        for (int r = 0; r < ROWS; ++r) peak_sum += peaks[r];
        // flat = [v for row in rows for v in row if v % 3 == 0] (the rows lie one after the other)
        const int n_flat = filter(shifted, N, flat, [](__m512i v) {
            return _mm512_cmple_epu32_mask(_mm512_mullo_epi32(v, _mm512_set1_epi32(static_cast<int>(0xAAAAAAABu))), _mm512_set1_epi32(0x55555555));
        });
        const int n_small = filter(halves, n_evens, small, [](__m512i v) { return _mm512_cmplt_epi32_mask(v, _mm512_set1_epi32(1000)); });
        std::int64_t small_sum = 0;
        for (int i = 0; i < n_small; ++i) small_sum += small[i];

        std::printf("step %d: evens=%d odds=%d square_sum=%lld big=%d mean=%.6f above=%d\n", step, n_evens, n_odds,
                    (long long)square_sum, n_big, mean, above);
        std::printf("  rises=%lld jump=%d hits=%d first=[", (long long)rises, jump, n_hits);
        for (int i = 0; i < n_hits && i < 3; ++i) std::printf(i ? ", %d" : "%d", hits[i]);
        std::printf("] peaks=%lld flat=%d small=%d small_sum=%lld\n", (long long)peak_sum, n_flat, n_small, (long long)small_sum);
    }
}
