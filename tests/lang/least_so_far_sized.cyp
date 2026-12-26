# cgen/under.rs with numbers of every size, and a limit that is a field of a struct; every result is compared with a loop that no rule knows
import random
struct Best[T]:
    low: T
    at: int
def under[T](xs: list[T], low: T, stop: T) -> (T, int, int):
    best = Best(low, -1)
    c = -5
    for c in range(len(xs)):
        if xs[c] < best.low:
            best = Best(xs[c], c)
            if best.low <= stop: break
    return best.low, best.at, c
def above[T](xs: list[T], top: T, stop: T) -> (T, int, int):
    at = -1
    c = -5
    for c, x in enumerate(xs):
        if x > top:
            top = x
            at = c
            if top >= stop: break
    return top, at, c
def plainly[T](xs: list[T], limit: T, stop: T, less: bool) -> (T, int, int):
    at = -1
    c = 0
    while c < len(xs):
        hit = xs[c] < limit if less else xs[c] > limit
        if hit:
            limit = xs[c]
            at = c
            if (limit <= stop) if less else (limit >= stop): return limit, at, c
        c += 1
    return limit, at, c - 1 if c > 0 else -5
def check[T](name: str, make: fn(int) -> T):
    wrong = 0
    total = 0
    for size in range(0, 140):
        for few in [3, 40, 1 << 40]:
            xs = [make(random.randrange(few)) for _ in range(size)]
            a, b, s, t = make(random.randrange(few)), make(0), make(1), make(random.randrange(1 << 40))
            wrong += under(xs, a, b) != plainly(xs, a, b, True)
            wrong += under(xs, t, s) != plainly(xs, t, s, True)
            wrong += above(xs, a, t) != plainly(xs, a, t, False)
            wrong += above(xs, b, a) != plainly(xs, b, a, False)
            total += 4
    print(name, wrong, "of", total)
def main():
    random.seed(5)
    check("i8", lambda k: i8(k % 256 - 128))
    check("u8", lambda k: u8(k % 256))
    check("i16", lambda k: i16(k % 65536 - 32768))
    check("u16", lambda k: u16(k % 65536))
    check("i32", lambda k: i32(k % (1 << 32) - (1 << 31)))
    check("u32", lambda k: u32(k % (1 << 32)))
    check("i64", lambda k: k * 8388607 - (1 << 62))
    check("u64", lambda k: u64(k) * u64(8388607))
    check("f32", lambda k: f32(k) - f32(20))
    check("float", lambda k: float(k) - 20.0)
