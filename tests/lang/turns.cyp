# Numbers that take turns, `state[i % 8]`: the compiler writes whole turns at once (cgen/turns.rs). With a number of turns that is no constant the loop stays as it is.
from random import Random

def stir(data: list[u8], first: int) -> list[u32]:
    h: list[u32] = [1, 2, 3, 4, 5, 6, 7, 8]
    for i, byte in enumerate(data, first):
        x = h[i % 8]
        x = (x << 5) +% x +% byte
        h[i % 8] = (x +% (x << 10)) ^ (x >> 6)
    return h
def stir_plain(data: list[u8], first: int, k: int) -> list[u32]:
    h: list[u32] = [1, 2, 3, 4, 5, 6, 7, 8]
    for i, byte in enumerate(data, first):
        x = h[i % k]
        x = (x << 5) +% x +% byte
        h[i % k] = (x +% (x << 10)) ^ (x >> 6)
    return h
def sums(a: list[f64], lo: int, hi: int) -> list[f64]:
    s = [0.0] * 4
    for i in range(lo, hi): s[i % 4] += a[i] * 0.1
    return s
def sums_plain(a: list[f64], lo: int, hi: int, k: int) -> list[f64]:
    s = [0.0] * 4
    for i in range(lo, hi): s[i % k] += a[i] * 0.1
    return s
def mask(a: list[u32], b: list[u32], out: list[u32]):
    for i in range(min(len(a), len(b))): out[i & 15] = out[i & 15] *% 31 +% a[i] ^ b[i]
def mask_plain(a: list[u32], b: list[u32], out: list[u32], k: int):
    for i in range(min(len(a), len(b))): out[i & k] = out[i & k] *% 31 +% a[i] ^ b[i]
def below_zero(n: int) -> list[u32]:
    h: list[u32] = [0] * 8
    for i in range(-n, n): h[i % 8] = h[i % 8] *% 3 +% 1
    return h
def below_zero_plain(n: int, k: int) -> list[u32]:
    h: list[u32] = [0] * 8
    for i in range(-n, n): h[i % k] = h[i % k] *% 3 +% 1
    return h
# The list that is changed is the one that is read
def own(a: list[u32]):
    for i, x in enumerate(a): a[i % 4] = a[i % 4] *% 7 +% x
def own_plain(a: list[u32], k: int):
    for i, x in enumerate(a): a[i % k] = a[i % k] *% 7 +% x
def last(data: list[u8]) -> str:
    h: list[u32] = [0] * 2
    i, byte, x = -1, u8(9), u32(5)
    for i, byte in enumerate(data):
        x = h[i % 2] +% byte
        h[i % 2] = x
    return f"{i} {byte} {x} {h}"
# A list that is too short: the error comes in the same round
def short(data: list[u8], h: list[u32]) -> str:
    try:
        for i, byte in enumerate(data): h[i % 8] = h[i % 8] +% byte
        return f"fine {h}"
    except IndexError as e: return f"{e} {h}"

def main():
    r = Random(3)
    data = [u8(r.randrange(256)) for _ in range(1000)]
    a = [r.random() for _ in range(1000)]
    b = [u32(r.randrange(1 << 32)) for _ in range(1000)]
    wrong = 0
    for n in list(range(70)) + [999, 1000]:
        for first in range(-9, 10): wrong += int(stir(data[:n], first) != stir_plain(data[:n], first, 8))
        for lo in range(10): wrong += int(sums(a, lo, max(lo, n)) != sums_plain(a, lo, max(lo, n), 4))
        x: list[u32] = [u32(i) for i in range(16)]
        y = x[:]
        mask(b[:n], b[1000 - n:], x)
        mask_plain(b[:n], b[1000 - n:], y, 15)
        wrong += int(x != y) + int(below_zero(n) != below_zero_plain(n, 8))
        p, q = b[:n], b[:n]
        own(p)
        own_plain(q, 4)
        wrong += int(p != q)
        # a part of the list that is changed as the other one
        mask(x, x, x)
        mask_plain(y, y, y, 15)
        wrong += int(x != y)
    print("wrong:", wrong)
    print(last([]), "|", last([u8(3)]), "|", last([u8(i) for i in range(21)]))
    few = [u8(i + 1) for i in range(20)]
    print(short(few, [0] * 8), "|", short(few, [0] * 5), "|", short(few[:3], [0] * 5))
main()
