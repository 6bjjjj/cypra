# The same with numbers of a fixed size and sums that leave their range in the middle of a loop, see cgen/remainders.rs: the field holds what the rounds before
# the error have added, as in a loop that is written with while.
class Box[T]:
    total: T
    rounds: int
    def __init__(self, total: T):
        self.total = total
        self.rounds = 0

def bytes_up(b: Box[u8], n: int, u: u8):
    for j in range(n):
        b.total += u8(j % 256) % u
def small_down(b: Box[i8], n: int, u: int):
    for j in range(n): b.total -= i8(j % u)
def half(b: Box[i16], n: int, u: i16):
    for j in range(n): b.total += i16(j) % u - 3
def word(b: Box[i32], n: int, u: i32):
    for j in range(n): b.total += i32(j) % u - i32(j) % 7
def natural(b: Box[u32], n: int, u: u32):
    for j in range(n): b.total -= u32(j) % u
def long(b: Box[u64], n: int, u: u64):
    for j in range(n): b.total += u64(j) % u + 1
def full(b: Box[int], n: int, u: int, k: int):
    for j in range(n): b.total += j % u - k
def local(n: int, u: u32) -> u32:
    s: u32 = 4294960000
    for j in range(n): s += u32(j) % u
    return s

def show[T](name: str, b: Box[T], f: Callable[[], None]):
    try:
        f()
        print(name, b.total)
    except OverflowError: print(name, "too large", b.total)

def main():
    for n in [200, 256, 300, 1000]:
        for u in [1, 2, 100]:
            a = Box[u8](7); show("u8", a, lambda: bytes_up(a, n, u8(u)))
            b = Box[i8](100); show("i8", b, lambda: small_down(b, n, u))
            c = Box[i16](0); show("i16", c, lambda: half(c, n * 30, i16(u)))
            d = Box[i32](2147480000); show("i32", d, lambda: word(d, n * 30, i32(u)))
            e = Box[u32](200000); show("u32", e, lambda: natural(e, n * 30, u32(u)))
            f = Box[u64](u64(18446744073709551615) - 100000); show("u64", f, lambda: long(f, n * 30, u64(u)))
            g = Box[int](9223372036854775807 - 100000); show("int", g, lambda: full(g, n * 30, u, 2))
            h = Box[int](-9223372036854775807); show("int", h, lambda: full(h, n * 30, u, 50))
            try: print("local", local(n, u32(u)))
            except OverflowError: print("local too large")

main()
