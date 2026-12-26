# Loops that get a version for newer processors (compiler/src/cgen/wide.rs): the same answers as Python's, whichever version runs
import math

def add(a: list[float], b: list[float], out: list[float]):
    for i in range(len(a)): out[i] = a[i] * 3.0 + b[i]
def scale(a: list[float], k: float) -> list[float]:
    r = [0.0] * len(a)
    for i in range(len(a)): r[i] = a[i] * k - 0.1
    return r
def total(a: list[int]) -> int:
    s = 0
    for x in a: s += x & 0xFFFF
    return s
def bits(a: list[int]) -> int:
    n = 0
    for x in a: n += x.bit_count()
    return n
def round_down(a: list[float]) -> int:
    n = 0
    for x in a: n += math.floor(x) * 2 - math.ceil(x)
    return n
# small functions inside of loops, one of them with a loop of its own
def lerp(x: float, y: float, t: float) -> float: return x + (y - x) * t
def blend(a: list[float], b: list[float], t: float) -> list[float]:
    r = [0.0] * len(a)
    for i in range(len(a)): r[i] = lerp(a[i], b[i], t)
    return r
def dot(a: list[float], b: list[float]) -> float:
    s = 0.0
    for i in range(len(a)): s += a[i] * b[i]
    return s
def times(m: list[list[float]], v: list[float]) -> list[float]: return [dot(row, v) for row in m]
# calls itself; the loop is before and after the call
def halves(a: list[int], lo: int, hi: int, depth: int) -> int:
    for i in range(lo, hi): a[i] = a[i] ^ depth
    if hi - lo < 2: return 1
    mid = (lo + hi) // 2
    n = halves(a, lo, mid, depth + 1) + halves(a, mid, hi, depth + 1)
    for i in range(lo, hi): a[i] = a[i] + 1
    return n
# an error in the middle leaves the part before it
def until(a: list[int], b: list[int]) -> int:
    n = 0
    try:
        for i in range(len(a)):
            b[i] = a[i] * 2
            n += 1
    except IndexError as e:
        return -n
    return n
def nested(a: list[int], k: int) -> list[int]:
    r = [0] * len(a)
    def shift(by: int):
        for i in range(len(a)): r[i] = a[i] + by
    shift(k)
    return r
def smooth(a: list[float], out: list[float], rounds: int):
    for _ in range(rounds):
        for i in range(1, len(a) - 1): out[i] = (a[i - 1] + a[i] + a[i + 1]) / 3.0
        for i in range(1, len(a) - 1): a[i] = out[i]
def pick(a: list[int], b: list[int], c: list[int]):
    for i in range(len(a)): c[i] = a[i] if a[i] > b[i] else b[i]

def main():
    # every length from 0 to more than two vectors of 64 bytes, so that each way of handling the rest is used
    for n in list(range(0, 40)) + [63, 64, 65, 127, 128, 129, 1000]:
        a = [(i * 37 % 101) / 7.0 - 5.0 for i in range(n)]
        b = [(i * 53 % 97) / 3.0 for i in range(n)]
        out = [0.0] * n
        add(a, b, out)
        k = [(i * 7919) ^ (i << 13) for i in range(n)]
        m = [0] * n
        pick(k, k[::-1], m)
        print(n, sum(out, 0.0), sum(scale(a, 1.7), 0.0), total(k), bits(k), round_down(a), sum(blend(a, b, 0.3), 0.0), dot(a, b), sum(nested(k, n)), sum(m))
        # the target must not be the list that is read, one element further
        add(a, out, a)
        print(repr(a[-1]) if a else "none")
    # special numbers
    odd = [0.0, -0.0, 0.5, -0.5, 1e300, -1e300, 4503599627370497.5, float("inf"), float("-inf"), float("nan"), 5e-324, 0.1]
    r = [0.0] * len(odd)
    add(odd, odd[::-1], r)
    print(r)
    print(scale(odd, -0.0))
    print([math.floor(x) for x in odd if abs(x) < 1e18], [math.ceil(x) for x in odd if abs(x) < 1e18])
    print(times([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], [0.5, 0.25, 0.125]))
    a = list(range(50))
    print(halves(a, 0, 50, 1), a)
    print(until([1, 2, 3], [0, 0]), until([1, 2], [0, 0]))
    v = [float(i % 17) for i in range(70)]
    smooth(v, [0.0] * 70, 20)
    print(v[35], sum(v))
    # functions as values: there is one of each
    fs = [add, add]
    print(fs[0] == fs[1], fs[0] == add)
    table = {"dot": dot}
    print(table["dot"]([1.0, 2.0], [3.0, 4.0]), table["dot"] == dot)
    try: print(round_down([1.5, float("nan")]))
    except ValueError as e: print(e)
    try: print(round_down([1.5, float("inf")]))
    except OverflowError as e: print(e)
main()
