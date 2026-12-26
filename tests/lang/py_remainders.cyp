# Sums of the remainders of a counter, see cgen/remainders.rs: every length, every divisor, the counter after the loop, and the errors
def cell(n: int, u: int, start: int) -> int:
    a = [start] * 3
    for j in range(n): a[1] += j % u
    return a[0] ^ a[1]

def cells(n: int, u: int) -> list[int]:
    a = [0] * 5
    for i in range(5):
        for j in range(n):
            a[i] += j % u
        a[i] += i
    return a

def last(n: int, u: int) -> list[int]:
    a = [7, 7]
    for j in range(n): a[-1] += j % u
    return a

def variable(lo: int, hi: int, u: int):
    s = 5
    j = -9
    for j in range(lo, hi): s += j % u
    return s, j

def fixed(lo: int, hi: int) -> int:
    s = 0
    for j in range(lo, hi): s += j % 40
    return s

def itself(n: int, u: int) -> int:
    for j in range(n): u += j % u
    return u

def limit(n: int, u: int) -> int:
    for j in range(n): n += j % u
    return n

def main():
    for n in [0, 1, 2, 63, 64, 65, 255, 256, 257, 258, 319, 320, 321, 384, 385, 1000, 10000]:
        for u in [1, 2, 3, 7, 40, 63, 64, 65, 100, 128, 255, 9999, 10000, 33554431, 33554432, 33554433, 1 << 40, -1, -7, -64]:
            print(n, u, cell(n, u, 3), cells(n, u), last(n, u), variable(0, n, u), itself(n, abs(u)), limit(n, u))
    for lo, hi in [(-500, 500), (-1, 700), (1, 700), (33, 1033), (1 << 40, (1 << 40) + 1000), (-900, -100), (5, 5), (9, 3)]:
        for u in [1, 5, 64, 77, 33554432, -3]: print(lo, hi, u, variable(lo, hi, u), fixed(lo, hi))
    for n in [0, 1, 1000]:
        try: print(cell(n, 0, 1))
        except ZeroDivisionError: print("zero", n)
        try: print(variable(0, n, 0))
        except ZeroDivisionError: print("zero", n)

main()
