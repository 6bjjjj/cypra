# large numbers together with small ones: products, comparisons, & and ** 2, with every length and sign
from bigint import BigInt, big

def show(a: BigInt, b: BigInt):
    p = a * b
    print(p, b * a == p, (a < b), (a <= b), (a > b), (a >= b), a == b, a != b, a & b, b & a, a ** 2, a + b, a - b, b - a)

def main():
    small = [0, 1, -1, 2, 3, 10, 255, 4294967295, 4294967296, -4294967297, 65537, 9223372036854775807, -9223372036854775807, -9223372036854775807 - 1]
    x = big(1)
    for i in range(9):
        x = x * 4294967291 + 77 * i
        for s in small:
            show(x, big(s))
            show(-x, big(s))
        print(x * 7, x * -9223372036854775807, x & 1, -x & 1, x & 4294967295, -x & 9223372036854775807, x & -2, x > 0, -x > 0)
    # all bits set: the largest carries
    for n in range(1, 330, 31):
        y = (big(1) << n) - 1
        for s in small: print(y * s, -y * s, y * y == y ** 2, y & s, -y & s)
        print(y * ((big(1) << 64) - 1), y * ((big(1) << 63) - 1), y * (big(1) << 63), y * (big(1) << 32))
    # squares and products modulo a number of 256 bits
    p = big(2) ** 256 - 2 ** 32 - 977
    a, b = big(3) ** 150, big(7) ** 85
    for i in range(60):
        a, b = a * b % p, (b * b - 8 * a) % p
        if i % 10 == 0: print(a, b, (a - b) ** 2 % p, (a - b) * 2 % p)
main()
