# a bit for each number, list[u32]
import sys

def nsieve(n: int):
    composite = [u32(0)] * ((n + 31) // 32)
    count = 0
    for i in range(2, n):
        if composite[i >> 5] >> (i & 31) & 1 == 0:
            count += 1
            for k in range(2 * i, n, i): composite[k >> 5] |= u32(1) << (k & 31)
    print(f"Primes up to {n:8} {count:8}")

def main():
    n = int(sys.argv[1])
    for i in range(3): nsieve(10000 << (n - i))
main()
