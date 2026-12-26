# BigInt
import sys
from bigint import BigInt, big
from math import log, tau

# a! * (1 / (a + 1)! + ... + 1 / b!) as a fraction, by halves
def sum_terms(a: int, b: int) -> (BigInt, BigInt):
    if b == a + 1: return (big(1), big(b))
    middle = (a + b) // 2
    p1, q1 = sum_terms(a, middle)
    p2, q2 = sum_terms(middle, b)
    return (p1 * q2 + p2, q1 * q2)

# Are k terms enough for n digits? log10(k!) by Stirling
def enough(k: int, n: int) -> bool: return k > 0 and (k * (log(k) - 1) + 0.5 * log(tau)) / log(10.0) >= n + 50

def terms(n: int) -> int:
    a, b = 0, 1
    while not enough(b, n): a, b = b, 2 * b
    while b - a > 1:
        m = (a + b) // 2
        if enough(m, n): b = m
        else: a = m
    return b

def main():
    n = int(sys.argv[1])
    p, q = sum_terms(0, terms(n) - 1)
    digits = str((p + q) * big(10) ** (n - 1) // q)
    for i in range(0, n, 10): print(f"{digits[i:min(i + 10, n)]:10}\t:{min(i + 10, n)}")
main()
