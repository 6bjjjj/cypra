# Hostile programs for cgen/under.rs: limits in structs and in self, lists that end early, shared limits, 64-bit limits, NaN and -0.0, threads
import random, threading
struct In:
    low: f64
    k: int
struct Out:
    x: In
    at: int
    def feed(self, xs: list[f64]) -> int:                # the limit is a field of self, which goes by address
        c = 0
        for i in range(150):
            if xs[i] < self.x.low:
                self.x.low = xs[i]
                self.at = i
                c += 1
                if c == 9: break
        return c
    def loud(self, xs: list[f64]) -> int:                # the method changes the limit in the middle of the rounds
        c = 0
        for i in range(150):
            if xs[i] < self.x.low:
                self.x.low = xs[i]
                self.lift(i)
                c += 1
        return c
    def lift(self, i: int):
        if i % 3 == 0: self.x = In(self.x.low + 40.0, i)
struct Box:
    xs: list[f64]
    o: Out
def nested(b: Box) -> str:                               # list and limit in one struct
    c = 0
    for i in range(140):
        if b.xs[i] < b.o.x.low:
            b.o.x.low = b.xs[i]
            c += i
            if c % 5 == 4: b.xs = [v + 1.0 for v in b.xs]
            if c > 900: b.xs = b.xs[:130]
    return f"{b.o.x.low} {c} {len(b.xs)}"
def short(xs: list[int], low: int) -> str:               # the list ends before the rounds do
    at = i = -1
    try:
        for i in range(200):
            if xs[i] < low:
                low = xs[i]
                at = i
    except IndexError as e: return f"{e} {i} {at} {low}"
    return f"{i} {at} {low}"
def short_copy(xs: list[int], low: int) -> str:
    x = at = i = -1
    try:
        for i in range(200):
            x = xs[i]
            if x > low:
                low = x
                at = i
                if low > 5000: xs.pop()
    except IndexError as e: return f"{e} {i} {at} {low} {x}"
    return f"{i} {at} {low} {x}"
def backwards(xs: list[int], low: int) -> str:
    at = i = 0
    for i in range(199, -1, -1):
        if xs[i] < low: low, at = xs[i], i
    for i in range(-150, 0):
        if xs[i] < low + 30: low, at = xs[i], at + i
    for i in range(0, 200, 2):
        if xs[i] < low + 60: low, at = xs[i], at + i
    return f"{i} {at} {low}"
def cell(xs: list[int], low: int) -> str:                # the limit is shared with an inner function
    def raise_it(): 
        nonlocal low
        low += 25
    c = 0
    for i in range(200):
        if xs[i] < low:
            low = xs[i]
            c += i
            raise_it()
    return f"{low} {c}"
def shifted(xs: list[int], low: int) -> str:             # element and limit from the same list, moved places
    c = 0
    for i in range(150):
        if xs[i + 50] < low:
            low = xs[i]
            c += i
        
    for i in range(150):
        if xs[199 - i] > low:
            low = xs[199 - i]
            c = c * 3 % 10007 + i
    return f"{low} {c}"
def wide_limits(k: int) -> str:
    xs = [0] * 128
    for i in range(128): xs[i] = 9223372036854775807 if i % 3 else i - 9223372036854775807
    if k: xs[k] = -9223372036854775807 - 1
    low, at = 9223372036854775807, -1
    for i, x in enumerate(xs):
        if x < low: low, at = x, i
    top, bt = -9223372036854775807 - 1, -1
    for i, x in enumerate(xs):
        if top < x: top, bt = x, i
    return f"{low} {at} {top} {bt}"
def nans() -> str:
    fs = [0.0] * 128
    nan = float("nan")
    out = ""
    for start in (nan, 0.0, -0.0, float("inf"), 5e-324, -float("inf")):
        for i in range(128): fs[i] = nan if i % 5 else -0.0 if i % 2 else 5e-324 * (40 - i % 77)
        low, at = start, -1
        for i, x in enumerate(fs):
            if x < low: low, at = x, i
        top, bt = start, -1
        for i, x in enumerate(fs):
            if x > top:
                top, bt = x, i
                if i > 90: fs[(i + 20) % 128] = float("inf")
        out += f"{low} {at} {top} {bt};"
    return out
def inside_out(n: int) -> str:                           # an outer loop writes the elements that the inner one reads, breaks out of both
    xs = [0] * 100
    s = 0
    for r in range(n):
        xs[(r * 31) % 100] = -r
        low = 5
        for i in range(100):
            if xs[i] < low:
                low = xs[i]
                xs[99 - i] = low + 3
                s = (s * 7 + i) % 100003
                if low < -190: return f"left {r} {i} {s}"
        else: s += 1
        if s % 1000 == 999: break
    return f"{s} {xs[:4]}"
def worker(k: int, out: list[str]):
    r = random.Random(k)
    xs = [r.randrange(10 ** 6) for _ in range(200)]
    out[k] = " ".join(short(xs, 10 ** 6 - j) for j in range(300))[-60:]
def main():
    random.seed(5)
    for t in range(6):
        fs = [random.random() * 100 for _ in range(160)]
        o = Out(In(200.0, 1), -1)
        a = o.feed(fs)
        p = Out(In(200.0, 1), -1)
        b = p.loud(fs)
        print(a, o.at, o.x.low, b, p.at, p.x.low, p.x.k, nested(Box(fs, Out(In(70.0, 1), 0))))
        try: print(Out(In(1e9, 0), 0).feed([200.0 - i for i in range(149 if t % 2 else 5)] ))
        except IndexError as e: print(e)
        xs = [random.randrange(10 ** [1, 2, 4][t % 3]) for _ in range(200)]
        for n in (0, 1, 7, 8, 9, 40, 99, 100, 101, 131, 199, 200):
            print(n, short(xs[:n], 10 ** 5), short(xs[:n], 0), short_copy(xs[:n], -1), short_copy(xs[:n], 10 ** 5))
        print(backwards(xs, 10 ** 5), cell(xs, 500), shifted(xs, 10 ** 5), wide_limits(t * 20), inside_out(50 * t))
    print(nans())
    out = [""] * 6
    ts = [threading.Thread(target=worker, args=(k, out)) for k in range(6)]
    for x in ts: x.start()
    for x in ts: x.join()
    print(out)
main()
