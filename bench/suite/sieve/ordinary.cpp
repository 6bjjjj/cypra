// Sieve of Eratosthenes on a vector of booleans, then the smallest prime factor of every number and Euler's totient on vectors of integers.
#include <algorithm>
#include <iostream>
#include <numeric>
#include <vector>

std::vector<int> primes_up_to(int n) {
    std::vector<bool> is_prime(n + 1, true);
    is_prime[0] = is_prime[1] = false;
    for (int i = 2; i * i <= n; ++i)
        if (is_prime[i])
            for (int j = i * i; j <= n; j += i) is_prime[j] = false;
    std::vector<int> primes;
    for (int i = 2; i <= n; ++i)
        if (is_prime[i]) primes.push_back(i);
    return primes;
}

std::vector<int> smallest_factors(int m, const std::vector<int>& primes) {
    std::vector<int> smallest(m + 1);
    std::iota(smallest.begin(), smallest.end(), 0);
    for (int p : primes) {
        if (static_cast<long long>(p) * p > m) break;
        for (int j = p * p; j <= m; j += p)
            if (smallest[j] == j) smallest[j] = p;
    }
    return smallest;
}

std::vector<long long> totients(int m, const std::vector<int>& smallest) {
    std::vector<long long> phi(m + 1);
    phi[1] = 1;
    for (int k = 2; k <= m; ++k) {
        int p = smallest[k];
        int rest = k / p;
        phi[k] = phi[rest] * (rest % p == 0 ? p : p - 1);
    }
    return phi;
}

int main() {
    const int n = 60'000'000;
    const std::vector<int> primes = primes_up_to(n);
    int largest_gap = 0;
    int twins = 0;
    for (size_t i = 1; i < primes.size(); ++i) {
        int gap = primes[i] - primes[i - 1];
        largest_gap = std::max(largest_gap, gap);
        if (gap == 2) ++twins;
    }
    std::cout << "primes up to " << n << ": " << primes.size() << ", largest " << primes.back() << ", sum "
              << std::accumulate(primes.begin(), primes.end(), 0LL) << ", largest gap " << largest_gap << ", twin pairs " << twins << '\n';

    const int m = 10'000'000;
    const std::vector<int> smallest = smallest_factors(m, primes);
    const std::vector<long long> phi = totients(m, smallest);
    std::cout << "smallest factors up to " << m << ": sum " << std::accumulate(smallest.begin(), smallest.end(), 0LL) << ", of " << m << ": "
              << smallest[m] << ", of " << m - 1 << ": " << smallest[m - 1] << '\n';
    std::cout << "totients up to " << m << ": sum " << std::accumulate(phi.begin(), phi.end(), 0LL) << ", phi(" << m << ") = " << phi[m]
              << ", phi(" << m - 1 << ") = " << phi[m - 1] << '\n';
}
