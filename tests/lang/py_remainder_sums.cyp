# Sums with remainders of a counter in every form, see cgen/remainders.rs: variables, fields, elements, + and -, several parts, temporary variables, two sums in
# one loop, sum(), counters that begin below zero or far away, and what the variables hold after the loop
class Tally:
    total: int
    size: int
    def __init__(self, size: int):
        self.total = 5
        self.size = size
    def run(self, n: int, u: int) -> int:
        for j in range(n): self.total += j % u
        return self.total
    def own_size(self, n: int) -> int:
        for j in range(n): self.total -= (j + 1) % self.size
        return self.total
    def itself(self, n: int) -> int:
        for j in range(n): self.size += j % self.size
        return self.size

def forward(lo: int, hi: int, u: int):
    s = 3; j = -9
    for j in range(lo, hi): s += j % u
    return s, j

def back(lo: int, hi: int, u: int) -> int:
    s = 3
    for j in range(lo, hi): s = s - j % u
    return s

def in_front(lo: int, hi: int, u: int) -> int:
    s = 3
    for j in range(lo, hi): s = j % u + s
    return s

def shifted(lo: int, hi: int, u: int, k: int) -> int:
    s = 0
    for j in range(lo, hi): s += (j + k) % u - (k - j) % 7 + (3 * j - 1) % (u + 1)
    return s

def more(n: int, u: int, k: int) -> int:
    s = 0
    for j in range(n): s += 2 * (j % u) - k + j - j % 10 * 3 + 1
    return s

def two(n: int, u: int):
    s = 0; t = 1; x = -1
    for j in range(n):
        x = j % u
        s += x
        t = t - x - j % 3
    return s, t, x

def used(n: int, u: int):
    s = 0; t = 0
    for j in range(n):
        s += j % u
        t += s % 5
    return s, t

def whole(n: int, u: int) -> int:
    return sum(j % u for j in range(n)) + sum([(j * 5) % u for j in range(3, n)])

def rows(n: int, u: int) -> list[int]:
    a = [0] * 4
    for i in range(4):
        for j in range(n): a[i] -= (i + j) % u
    return a

def main():
    for n in [0, 1, 64, 255, 256, 257, 320, 321, 322, 1000, 5000]:
        for u in [1, 2, 7, 64, 100, 4999, 33554431, 33554432, 33554433, -1, -9]:
            t = Tally(abs(u))
            print(n, u, t.run(n, u), t.own_size(n), t.itself(n), more(n, u, 4), more(n, u, -40000000), two(n, u), used(n, u), whole(n, u), rows(n, u))
    for lo, hi in [(-700, 500), (-1, 700), (33, 1033), (1 << 40, (1 << 40) + 1000), ((1 << 50) - 500, (1 << 50) + 500), (1 << 60, (1 << 60) + 300), (-900, -100), (9, 3)]:
        for u in [1, 5, 64, 77, 33554432, -3]:
            print(lo, hi, u, forward(lo, hi, u), back(lo, hi, u), in_front(lo, hi, u), shifted(lo, hi, u, 11), shifted(lo, hi, u, -1000), shifted(lo, hi, u, 1 << 30))
    for n in [0, 1, 1000]:
        try: print(whole(n, 0))
        except ZeroDivisionError: print("zero", n)
        t = Tally(0)
        try: print(t.own_size(n))
        except ZeroDivisionError: print("zero", n, t.total)

main()
