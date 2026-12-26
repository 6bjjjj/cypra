# Sieve of Eratosthenes on a list of booleans, then the smallest prime factor of every number and Euler's totient on lists of integers.
from math import isqrt


def primes_up_to(n):
    is_prime = [True] * (n + 1)
    is_prime[0] = is_prime[1] = False
    for i in range(2, isqrt(n) + 1):
        if is_prime[i]:
            for j in range(i * i, n + 1, i):
                is_prime[j] = False
    return [i for i in range(n + 1) if is_prime[i]]


def smallest_factors(m, primes):
    smallest = list(range(m + 1))
    for p in primes:
        if p * p > m:
            break
        for j in range(p * p, m + 1, p):
            if smallest[j] == j:
                smallest[j] = p
    return smallest


def totients(m, smallest):
    phi = [0] * (m + 1)
    phi[1] = 1
    for k in range(2, m + 1):
        p = smallest[k]
        rest = k // p
        phi[k] = phi[rest] * (p if rest % p == 0 else p - 1)
    return phi


def main():
    n = 60_000_000
    primes = primes_up_to(n)
    largest_gap = max(b - a for a, b in zip(primes, primes[1:]))
    twins = sum(1 for a, b in zip(primes, primes[1:]) if b - a == 2)
    print(f"primes up to {n}: {len(primes)}, largest {primes[-1]}, sum {sum(primes)}, largest gap {largest_gap}, twin pairs {twins}")

    m = 10_000_000
    smallest = smallest_factors(m, primes)
    phi = totients(m, smallest)
    print(f"smallest factors up to {m}: sum {sum(smallest)}, of {m}: {smallest[m]}, of {m - 1}: {smallest[m - 1]}")
    print(f"totients up to {m}: sum {sum(phi)}, phi({m}) = {phi[m]}, phi({m - 1}) = {phi[m - 1]}")
