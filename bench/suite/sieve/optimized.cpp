// Sieve of Eratosthenes, then the smallest prime factor of every number and Euler's totient: the same algorithms, tuned.
//  - the sieve stores odd numbers only, one byte each (2 is the only even prime), and works through segments of 32 KB that
//    stay in the L1 cache; in every segment the multiples of every odd prime up to sqrt(n) are crossed off one by one from p * p
//    on, as in the program (no wheel: no pattern of small primes is copied);
//  - primes are collected without branches; the gap and twin statistics come from one pass;
//  - the factor table uses 32-bit integers and is filled in blocks that stay in the L2 cache; going through the primes from the
//    largest down, every store is unconditional (the smallest prime factor is written last);
//  - the totient uses 32-bit integers, and "p divides k / p" is read from the factor table instead of a second division.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <vector>

namespace {

uint32_t isqrt(uint64_t n) {
    uint64_t r = 0;
    while ((r + 1) * (r + 1) <= n) ++r;
    return uint32_t(r);
}

std::vector<uint32_t> primes_up_to(uint32_t n) {
    const uint32_t root = isqrt(n);
    // Odd primes up to sqrt(n), with a plain sieve.
    std::vector<uint8_t> small(root + 1, 1);
    std::vector<uint32_t> sieving;
    for (uint32_t i = 3; i <= root; i += 2)
        if (small[i]) {
            sieving.push_back(i);
            for (uint32_t j = i * i; j <= root; j += 2 * i) small[j] = 0;
        }
    constexpr uint32_t SEG = 32768;
    // Index (odd-index space: index i stands for 2i + 1) of the next multiple to cross off, for every odd sieving prime.
    std::vector<uint32_t> next(sieving.size());
    for (size_t k = 0; k < sieving.size(); ++k) next[k] = (sieving[k] * sieving[k]) / 2;

    const uint32_t odd_count = (n - 1) / 2 + 1;  // odd numbers 1, 3, ..., up to n
    const double ln = __builtin_log(double(n));
    std::vector<uint32_t> primes(size_t(1.26 * n / ln) + 64);
    uint32_t* out = primes.data();
    if (n >= 2) *out++ = 2;
    alignas(64) static uint8_t seg[SEG];
    for (uint32_t lo = 0; lo < odd_count; lo += SEG) {
        const uint32_t len = std::min(SEG, odd_count - lo);
        std::memset(seg, 1, len);
        if (lo == 0) seg[0] = 0;  // 1 is not prime
        const uint32_t hi = lo + len;
        for (size_t k = 0; k < sieving.size(); ++k) {
            const uint32_t p = sieving[k];
            uint32_t j = next[k];
            for (; j < hi; j += p) seg[j - lo] = 0;
            next[k] = j;
        }
        uint32_t number = 2 * lo + 1;
        for (uint32_t i = 0; i < len; ++i, number += 2) {
            *out = number;
            out += seg[i];
        }
    }
    primes.resize(out - primes.data());
    return primes;
}

std::vector<uint32_t> smallest_factors(uint32_t m, const std::vector<uint32_t>& primes) {
    std::vector<uint32_t> smallest(m + 1);
    for (uint32_t i = 0; i <= m; ++i) smallest[i] = i;
    size_t count = 0;
    while (count < primes.size() && uint64_t(primes[count]) * primes[count] <= m) ++count;
    std::vector<uint32_t> next(count);
    for (size_t k = 0; k < count; ++k) next[k] = primes[k] * primes[k];
    constexpr uint32_t BLOCK = 1 << 16;  // 256 KB of the table
    uint32_t* s = smallest.data();
    for (uint64_t lo = 0; lo <= m; lo += BLOCK) {
        const uint32_t hi = uint32_t(std::min<uint64_t>(lo + BLOCK, uint64_t(m) + 1));
        for (size_t k = count; k-- > 0;) {
            const uint32_t p = primes[k];
            uint32_t j = next[k];
            for (; j < hi; j += p) s[j] = p;
            next[k] = j;
        }
    }
    return smallest;
}

std::vector<uint32_t> totients(uint32_t m, const std::vector<uint32_t>& smallest) {
    std::vector<uint32_t> phi(m + 1);
    const uint32_t* s = smallest.data();
    uint32_t* f = phi.data();
    f[0] = 0;
    f[1] = 1;
    for (uint32_t k = 2; k <= m; ++k) {
        const uint32_t p = s[k];
        const uint32_t rest = k / p;
        f[k] = f[rest] * (s[rest] == p ? p : p - 1);
    }
    return phi;
}

uint64_t sum(const std::vector<uint32_t>& xs) {
    uint64_t total = 0;
    for (uint32_t x : xs) total += x;
    return total;
}

}  // namespace

int main() {
    const uint32_t n = 60'000'000;
    const std::vector<uint32_t> primes = primes_up_to(n);
    uint32_t largest_gap = 0, twins = 0;
    for (size_t i = 1; i < primes.size(); ++i) {
        const uint32_t gap = primes[i] - primes[i - 1];
        largest_gap = std::max(largest_gap, gap);
        twins += gap == 2;
    }
    std::printf("primes up to %u: %zu, largest %u, sum %llu, largest gap %u, twin pairs %u\n", n, primes.size(), primes.back(),
                (unsigned long long)sum(primes), largest_gap, twins);

    const uint32_t m = 10'000'000;
    const std::vector<uint32_t> smallest = smallest_factors(m, primes);
    const std::vector<uint32_t> phi = totients(m, smallest);
    std::printf("smallest factors up to %u: sum %llu, of %u: %u, of %u: %u\n", m, (unsigned long long)sum(smallest), m, smallest[m], m - 1,
                smallest[m - 1]);
    std::printf("totients up to %u: sum %llu, phi(%u) = %u, phi(%u) = %u\n", m, (unsigned long long)sum(phi), m, phi[m], m - 1, phi[m - 1]);
}
