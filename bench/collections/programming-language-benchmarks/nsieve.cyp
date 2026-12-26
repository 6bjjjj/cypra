# list[bool]
import sys

def nsieve(n: int):
    prime = [True] * n
    count = 0
    for i in range(2, n):
        if prime[i]:
            count += 1
            for k in range(2 * i, n, i): prime[k] = False
    print(f"Primes up to {n:8} {count:8}")

def main():
    n = int(sys.argv[1])
    for i in range(3): nsieve(10000 << (n - i))
main()
