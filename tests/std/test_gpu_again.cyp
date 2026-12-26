# Loops whose numbers repeat: when all numbers that go from round to round have the same bits as after an earlier round, the rounds that are left are not made (compiler/src/gpu/again.rs).
# The processor makes all of them, so every test compares the two. The numbers stay small multiples of 1/1024 or are whole, so that the order of rounding does not matter, or the
# card is compared with itself.
import bits
import gpu

gpu._all(True)

def both(f) -> bool:
    gpu.use(True)
    p = f()
    gpu.use(False)
    q = f()
    gpu.use(True)
    if p != q:
        n = 0
        for i in range(len(p)):
            if p[i] != q[i] and n < 5:
                print("at", i, "card", p[i], "processor", q[i])
                n += 1
    return p == q

def wrong(f) -> str:
    try:
        f()
        gpu.sync()      # (the card tells it then)
    except (ZeroDivisionError, OverflowError, ValueError, RuntimeError) as e: return type(e).__name__
    return ""

# ---- whole numbers: cycles of every length, after ways of every length
@gpu
def squares(out: gpu.Array2[i32], limit: int, m: i32):
    n, k = out.shape
    parallel for i in range(n):
        x = i32(i)
        r = 0
        while r < limit and x != 7:
            x = (x * x + 1) % m
            r += 1
        out[i, 0] = i32(r)
        out[i, 1] = x
def squares_of(limit: int, m: int) -> list[i32]:
    out = gpu.zeros((600, 2), i32)
    squares(out, limit, i32(m))
    return out.ravel()
test "the number after the loop is the right one of the cycle":
    for limit in [0, 1, 63, 64, 95, 96, 97, 127, 128, 129, 191, 200, 1000, 1001, 1002, 1003, 1004, 1005, 1006, 1007, 4099, 70001]:
        assert both(lambda: squares_of(limit, 1009))
    for m in [2, 3, 97, 128, 1000, 10007, 30011, 46337]: assert both(lambda: squares_of(5000, m))

# a cycle whose length nobody finds in time, and one that is as long as the loop
@gpu
def round_and_round(out: gpu.Array[i32], limit: int):
    parallel for i in range(len(out)):
        x = 0
        n = 0
        while n < limit and x >= 0:
            x = x + 1 if x < i else 0
            n += 1
        out[i] = i32(x * 100000 + n % 1000)
def rounds_of(limit: int) -> list[i32]:
    out = gpu.zeros(700, i32)
    round_and_round(out, limit)
    return out.tolist()
test "cycles of every length":
    for limit in [100, 777, 1000, 3000, 20011]: assert both(lambda: rounds_of(limit))

# ---- f32, with several counters, forwards and backwards
@gpu
def counters(out: gpu.Array2[int], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        a = b = f32(0)
        c = f32(i % 25) / 8 - 2
        r, k, back, big = 0, 5, 1000, 3000000000
        while r < limit and a * a + b * b <= 4.0:
            a, b = f32(int((a * a - b * b + c) * 16)) / 16, f32(int(2.0 * a * b * 16)) / 16
            k += 3
            r += 1
            back -= 2
            big += 7
        out[i, 0], out[i, 1], out[i, 2], out[i, 3] = r, k, back, big
        out[i, 4], out[i, 5] = int(a * 16), int(b * 16)
def counters_of(limit: int) -> list[int]:
    out = gpu.zeros((50, 6), int)
    counters(out, limit)
    return out.ravel()
test "more than one counter":
    for limit in [10, 100, 1000, 100000]: assert both(lambda: counters_of(limit))

# ---- the counter may be equal to its limit; it does not have to start at 0
@gpu
def up_to(out: gpu.Array2[i32], low: int, high: int):
    n, m = out.shape
    parallel for i in range(n):
        x = i32(i)
        r = low + i
        while r <= high and x != 3:
            x = (x * 5 + 2) % 64
            r += 1
        out[i, 0], out[i, 1] = i32(r), x
def up_to_of(low: int, high: int) -> list[i32]:
    out = gpu.zeros((64, 2), i32)
    up_to(out, low, high)
    return out.ravel()
test "up to and with the limit":
    for high in [-5, 0, 95, 96, 97, 160, 161, 162, 163, 1000, 66000]:
        assert both(lambda: up_to_of(0, high))
        assert both(lambda: up_to_of(-300, high))

# ---- `for` with `break`: the variable of the loop, and what is made of it
@gpu
def steps_until(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, last, found, seen = i32(i), -1, -1, 0
        for r in range(limit):
            last = r
            if x == 11:
                found = r
                break
            x = (x * x + 3) % 509
            seen = r + 1
        out[i, 0], out[i, 1], out[i, 2], out[i, 3] = i32(last), i32(found), i32(seen), x
def steps_until_of(limit: int) -> list[i32]:
    out = gpu.zeros((509, 4), i32)
    steps_until(out, limit)
    return out.ravel()
# on the way out numbers are set that the next round would read
@gpu
def last_words(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, y, found = i32(i), i32(1), -1
        for r in range(limit):
            if x == 11:
                x = y + 5
                y = 0
                found = r * 3
                break
            y = (y + x) % 13
            x = (x * x + y) % 101
        out[i, 0] = i32(found)
@gpu
def no_way_out(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, y, last = i32(i), i32(3), 0
        for r in range(5, limit):
            last = r
            x = (x * 7 + y) % 83
            y = (y * y + 2) % 19
        out[i, 0], out[i, 1], out[i, 2] = x, y, i32(last)
@gpu
def picture(out: gpu.Array2[i32], limit: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            cx, cy = f32(x) / f32(w) * 3.5 - 2.5, f32(y) / f32(h) * 2.0 - 1.0
            a = b = f32(0)
            n = limit
            for k in range(limit):
                if a * a + b * b > 4.0:
                    n = k
                    break
                a, b = a * a - b * b + cx, 2.0 * a * b + cy
            out[y, x] = i32(n)
@gpu
def picture2(out: gpu.Array2[i32], limit: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            cx, cy = f32(x) / f32(w) * 3.5 - 2.5, f32(y) / f32(h) * 2.0 - 1.0
            a = b = f32(0)
            n = 0
            while n < limit and a * a + b * b <= 4.0:
                a, b = a * a - b * b + cx, 2.0 * a * b + cy
                n += 1
            out[y, x] = i32(n)
test "a loop with break":
    for limit in [0, 1, 70, 95, 96, 100, 500, 1000, 3001]:
        assert both(lambda: steps_until_of(limit))
        assert both(lambda: table_of(last_words, 101, 1, limit))
        assert both(lambda: table_of(no_way_out, 83, 3, limit))
def nearly(a: list[i32], b: list[i32]) -> bool:
    # near to the edge of the set every rounding decides: card and processor may differ in a few points, but not in those that never leave
    n = sum([1 for i in range(len(a)) if a[i] != b[i]])
    return n * 100 <= len(a)
test "a picture":
    p, q = gpu.zeros((90, 160), i32), gpu.zeros((90, 160), i32)
    for limit in [50, 1000, 100000]:
        picture(p, limit)
        picture2(q, limit)
        assert nearly(p.ravel(), q.ravel())
        gpu.use(False)
        picture2(q, limit)
        gpu.use(True)
        assert nearly(p.ravel(), q.ravel())
        assert p[45, 100] == limit and q[45, 100] == limit and p[0, 0] == q[0, 0]

# ---- bits, not ==: 0.0 and -0.0 are equal, and what follows from them is not; a NaN is not equal to itself, and yet nothing changes any more
@gpu
def signs(out: gpu.Array2[u32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x = f32(0) if i % 2 == 0 else -f32(0)
        turns = 0
        for r in range(limit):
            x = -x
            turns += 1
        out[i, 0], out[i, 1] = bits.f32_bits(x), u32(turns)
@gpu
def nans(out: gpu.Array2[f32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x = f32(i) - f32(3)
        for r in range(limit):
            x = x * x if x < 1e30 else x - x
        out[i, 0], out[i, 1] = f32(1) if x != x else f32(0), f32(limit)
test "bits":
    for limit in [96, 97, 128, 129, 1000, 1001]:
        def f():
            out = gpu.zeros((16, 2), u32)
            signs(out, limit)
            return out.ravel()
        assert both(f)
    out = gpu.zeros((8, 2))
    nans(out, 1000)
    assert [out[i, 0] for i in range(2, 5)] == [f32(0)] * 3 and out[7, 1] == 1000     # (the others are a NaN in the end; some drivers do not tell)

# ---- it must not apply: the counter is read, something else changes every round, somebody writes, random numbers
@gpu
def depends(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, r = i32(i), 0
        while r < limit and x != 1000:
            x = (x + (1 if r == 700 else 0)) % 50    # nothing changes for 700 rounds
            r += 1
        out[i, 0], out[i, 1] = x, i32(r)
@gpu
def last_moment(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, r = i32(i), 0
        while r < limit and (x != 5 or r < 800):
            x = (x * 3) % 40
            r += 1
        out[i, 0], out[i, 1] = x, i32(r)
@gpu
def writes(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, r = i32(i), 0
        while r < limit and x < 100:
            x = (x * 3) % 40
            out[i, 1] += 1
            r += 1
        out[i, 0] = x
@gpu
def random_ones(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        rng = gpu.Random(5, i)
        hits = 0
        for r in range(limit):
            x, y = rng.random(), rng.random()
            if x * x + y * y < 1: hits += 1
        out[i, 0] = i32(hits)
@gpu
def seldom(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, hits, r = i32(i), 0, 0
        while r < limit and x >= 0:
            x = (x * 7 + 3) % 41
            if x == 17: hits += 1       # for some of them it goes on and on
            r += 1
        out[i, 0], out[i, 1] = x, i32(hits)
test "loops that do not repeat":
    for limit in [100, 701, 1000, 5000]:
        for f in [depends, last_moment, writes, random_ones, seldom]:
            def g():
                out = gpu.zeros((64, 2), i32)
                f(out, limit)
                return out.ravel()
            assert both(g)

# ---- mistakes are still found, in the first round in which they happen and in the last one
@gpu
def faults(out: gpu.Array[i32], limit: int, d: i32, big: i32):
    parallel for i in range(len(out)):
        x, y, r = i32(0), i32(0), 0
        while r < limit and x != 9999:
            x = (x * 3 + 1) % 32        # 16 numbers one after the other, 13 is one of them
            y = 100 // (x - d) + x * big
            r += 1
        out[i] = x + y % 1000
@gpu
def checks(out: gpu.Array[i32], limit: int, wrong: i32):
    table = [i32(3), i32(1), i32(0), i32(4), i32(2)]
    parallel for i in range(len(out)):
        x, r = i32(i % 5), 0
        while r < limit and x >= 0:
            x = table[x]
            if x == wrong: raise ValueError("wrong number")
            r += 1
        out[i] = x
test "mistakes":
    out = gpu.zeros(20, i32)
    for on in [True, False]:
        gpu.use(on)
        faults(out, 1000, 99, 1)
        assert wrong(lambda: faults(out, 1000, 13, 1)) == "ZeroDivisionError"
        assert wrong(lambda: faults(out, 1000, 99, 2000000000)) == "OverflowError"
        checks(out, 1000, 9)
        assert wrong(lambda: checks(out, 1000, 4)) == "ValueError"
    gpu.use(True)
    assert both(lambda: checked(1000)) and both(lambda: checked(1001)) and both(lambda: checked(1002))
def checked(limit: int) -> list[i32]:
    out = gpu.zeros(20, i32)
    checks(out, limit, 9)
    return out.tolist()

# ---- in another loop, with inner loops, with bool, u32, f64 and int, and lists that nobody changes
@gpu
def in_a_loop(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        x, total = i32(i), 0
        for s in range(4):
            r = 0
            while r < limit and x != 13:
                x = (x * x + i32(s)) % 211
                r += 1
            total += r
            x += 1
        out[i, 0], out[i, 1] = x, i32(total)
@gpu
def inner_loops(out: gpu.Array2[i32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        a, b, r = i32(i % 32), i32(1), 0
        while r < limit and a + b < 1000:
            t = i32(0)
            for k in range(3):
                if k == 1 and a > 20: continue
                t += a * i32(k) + b
            a, b = b, t % 37
            r += 1
        out[i, 0], out[i, 1] = a * 100 + b, i32(r)
@gpu(f64=True)
def kinds(out: gpu.Array2[int], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        up, word, wide, real = i % 2 == 0, u32(i) + 4000000000, 5000000000 + i, float(i)
        r = 0
        while r < limit and real < 1e9:
            up = not up
            word = word // 2 + 5
            wide = wide // 3 + 1 if up else wide
            real = real * 0.5 + 1.0
            r += 1
        out[i, 0], out[i, 1], out[i, 2], out[i, 3] = int(up), int(word), wide, int(real * 1000000)
@gpu
def follow(out: gpu.Array2[i32], next: gpu.Array[u32], limit: int):
    n, m = out.shape
    parallel for i in range(n):
        at, r = u32(i), 0
        while r < limit and at != 5:
            at = next[at]
            r += 1
        out[i, 0], out[i, 1] = i32(at), i32(r)
def next_ones(limit: int) -> list[i32]:
    out = gpu.zeros((300, 2), i32)
    follow(out, gpu.array([u32((i * i + 7) % 300) for i in range(300)], u32), limit)
    return out.ravel()
def table_of(f, n: int, m: int, limit: int) -> list[i32]:
    out = gpu.zeros((n, m), i32)
    f(out, limit)
    return out.ravel()
def kinds_of(limit: int) -> list[int]:
    out = gpu.zeros((64, 4), int)
    kinds(out, limit)
    return out.ravel()
test "all kinds of numbers and loops":
    for limit in [90, 128, 1000, 1001, 1002, 1003]:
        assert both(lambda: table_of(in_a_loop, 211, 2, limit))
        assert both(lambda: table_of(inner_loops, 64, 2, limit))
        assert both(lambda: kinds_of(limit))
        assert both(lambda: next_ones(limit))

# ---- a way of more than 65536 rounds, and more rounds than a loop may make: this is an error as before
@gpu
def long_way(out: gpu.Array2[i32], limit: int, m: i32):
    n, k = out.shape
    parallel for i in range(n):
        x, r = i32(i), 0
        while r < limit and x >= 0:
            x = x - 1 if x > 0 else m
            r += 1
        out[i, 0], out[i, 1] = x, i32(r)
test "very many rounds":
    for m in [10, 40000, 100000]:
        def f():
            out = gpu.zeros((8, 2), i32)
            long_way(out, 1000003, i32(m))
            return out.ravel()
        assert both(f)
    out = gpu.zeros((8, 2), i32)
    # without the rule this may take a card more than the second that it has
    if wrong(lambda: long_way(out, 20000000, 6)) == "": assert out[3, 1] == 20000000 and out[3, 0] == (3 - 20000000) % 7
    assert wrong(lambda: long_way(out, 140000000, 6)) == "RuntimeError"
