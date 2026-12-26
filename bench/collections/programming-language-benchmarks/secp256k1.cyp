# BigInt
import sys
from bigint import BigInt, big, divmod

P = big(2) ** 256 - 2 ** 32 - 977                        # the field
N = big("fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141", 16)      # the number of points
GX = big("79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798", 16)
GY = big("483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8", 16)
BETA = big("7ae96a2b657c07106e64479eac3434e99cf0497512f58995c1396c28719501ee", 16)
A1 = big("3086d221a7d46bcde86c90e49284eb15", 16)
B1 = -big("e4437ed6010e88286f547fa90abfe4c3", 16)
A2 = big("114ca50f7a8e2f3f657c1108d9d44cfd8", 16)
KEY = big("2DEE927079283C3C4FCA3EF970FF4D38B64592E3FE0AB0DAD9132D70B5BC7693", 16)

# A point of the curve y^2 = x^3 + 7: (x / z^2, y / z^3)
struct Point:
    x: BigInt
    y: BigInt
    z: BigInt

    def double(self) -> Point:
        a = self.x * self.x % P
        b = self.y * self.y % P
        c = b * b % P
        d = 2 * ((self.x + b) ** 2 - a - c) % P
        e = 3 * a % P
        x = (e * e - 2 * d) % P
        return Point(x, (e * (d - x) - 8 * c) % P, 2 * self.y * self.z % P)

    def __add__(self, o: Point) -> Point:
        if o.x == 0 or o.y == 0: return self
        if self.x == 0 or self.y == 0: return o
        z1z1 = self.z * self.z % P
        z2z2 = o.z * o.z % P
        u1 = self.x * z2z2 % P
        s1 = self.y * o.z * z2z2 % P
        h = (o.x * z1z1 - u1) % P
        r = (o.y * self.z % P * z1z1 - s1) % P
        if h == 0: return self.double() if r == 0 else ZERO
        hh = h * h % P
        hhh = h * hh % P
        v = u1 * hh % P
        x = (r * r - hhh - 2 * v) % P
        return Point(x, (r * (v - x) - s1 * hhh) % P, self.z * o.z * h % P)

    def __neg__(self) -> Point: return Point(self.x, -self.y % P, self.z)

    # k times this point: k is split into two halves, k = k1 + k2 * lambda (mod N), that share the doublings
    def __mul__(self, k: BigInt) -> Point:
        negative1, k1, negative2, k2 = split(k)
        p1, p2, d = ZERO, ZERO, self
        while k1 > 0 or k2 > 0:
            if k1 & 1 == 1: p1 += d
            if k2 & 1 == 1: p2 += d
            d = d.double()
            k1 >>= 1
            k2 >>= 1
        if negative1: p1 = -p1
        if negative2: p2 = -p2
        return p1 + Point(p2.x * BETA % P, p2.y, p2.z)

    # The same point with z = 1
    def affine(self) -> Point:
        i = invert(self.z)
        return Point(self.x * i * i % P, self.y * i * i % P * i % P, big(1))

ZERO = Point(big(0), big(1), big(0))

# 1 / number in the field, by Euclid
def invert(number: BigInt) -> BigInt:
    a, b = number % P, P
    x, u = big(0), big(1)
    while a != 0:
        q, r = divmod(b, a)
        x, u = u, x - u * q
        a, b = r, a
    return x % P

def nearest(a: BigInt, b: BigInt) -> BigInt: return (a + b // 2) // b

def split(k: BigInt) -> (bool, BigInt, bool, BigInt):
    c1 = nearest(A1 * k, N)
    c2 = nearest(-B1 * k, N)
    k1 = (k - c1 * A1 - c2 * A2) % N
    k2 = (-c1 * B1 - c2 * A1) % N
    negative1, negative2 = k1.bit_length() > 128, k2.bit_length() > 128
    return (negative1, N - k1 if negative1 else k1, negative2, N - k2 if negative2 else k2)

def main():
    p = Point(GX, GY, big(1))
    for _ in range(int(sys.argv[1])): p = (p * KEY).affine()
    print(f"{p.x:x},{p.y:x}")
main()
