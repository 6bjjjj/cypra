# Blocks of threads that share inner loops, their common memory, and additions that are collected (compiler/src/gpu/team.rs). Everything is also calculated by ordinary code
import gpu

gpu._all(True)          # also the short loops, for which the processor would be chosen

def near(a: float, b: float) -> bool: return abs(a - b) <= 1e-4 * max(1.0, abs(a), abs(b))

test "products of matrices of all shapes":
    for n, inner, m in [(64, 64, 64), (128, 128, 128), (129, 17, 200), (300, 257, 131), (70, 1, 90), (256, 300, 64), (250, 40, 830)]:
        x = [[f32((i * 7 + j * 3) % 11) - 5 for j in range(inner)] for i in range(n)]
        y = [[f32((i + j * 5) % 7) - 3 for j in range(m)] for i in range(inner)]
        r = (gpu.array(x) @ gpu.array(y)).tolist()
        for i in range(0, n, 13):
            for j in range(m):
                s = 0.0
                for k in range(inner): s += float(x[i][k]) * float(y[k][j])
                assert float(r[i][j]) == s, f"{n} {inner} {m}: {i} {j}: {r[i][j]} {s}"

test "running sums of all lengths and types":
    for n in [1, 15, 16, 17, 255, 256, 257, 4095, 4096, 4097, 10000, 100003]:
        a = [f32(i * 7 % 13) - 6 for i in range(n)]
        r = gpu.cumsum(gpu.array(a)).tolist()
        s = 0.0
        for i in range(n):
            s += float(a[i])
            assert float(r[i]) == s, f"{n}: {i}"
        b = [i * 31 % 101 - 50 for i in range(n)]
        q = gpu.cumsum(gpu.array(b)).tolist()
        t = 0
        for i in range(n):
            t += b[i]
            assert q[i] == t, f"int {n}: {i}"

@gpu
def count(keys: gpu.Array[u32], hist: gpu.Array[u32], n: int):
    parallel for i in range(len(keys)): hist[int(keys[i]) % n] += 1
@gpu
def extremes(xs: gpu.Array[i32], low: gpu.Array[i32], high: gpu.Array[i32], weight: gpu.Array[f32]):
    n = len(low)
    parallel for i in range(len(xs)):
        low[i % n] = min(low[i % n], xs[i])
        high[i % n] = max(high[i % n], xs[i])
        weight[i % n] += 0.5
test "additions to short and long lists":
    rng = gpu.Random(3)
    keys = [rng.bits() for i in range(200000)]
    for n in [1, 7, 256, 1000, 1024, 1025, 5000]:
        want = [0] * n
        for k in keys: want[int(k) % n] += 1
        hist = gpu.zeros(n, u32)
        k = gpu.array(keys)
        count(k, hist, n)
        count(k, hist, n)
        assert [int(x) for x in hist.tolist()] == [2 * x for x in want], f"{n}"
    xs = [i32(int(rng.bits() % 100000) - 50000) for i in range(50000)]
    for n in [3, 900, 3000]:
        low, high, weight = gpu.full(n, i32(1000000)), gpu.full(n, i32(-1000000)), gpu.zeros(n)
        extremes(gpu.array(xs), low, high, weight)
        for j in range(n):
            mine = [int(xs[i]) for i in range(j, len(xs), n)]
            assert int(low[j]) == min(mine) and int(high[j]) == max(mine) and float(weight[j]) == len(mine) * 0.5, f"{n} {j}"

@gpu
def overflowing(keys: gpu.Array[u32], hist: gpu.Array[u32]):
    parallel for i in range(len(keys)): hist[int(keys[i])] += u32(2000000000)
test "an overflow is seen in the memory of a block, too":
    failed = False
    try:
        overflowing(gpu.zeros(1000, u32), gpu.zeros(4, u32))
        gpu.sync()
    except OverflowError: failed = True
    assert failed

# median of 5 x 5 pixels would need sorting; this one shares a tile of the picture between the threads of a block
@gpu
def tiles(src: gpu.Array2[f32], dst: gpu.Array2[f32], totals: gpu.Array[f32], most: gpu.Array[i32]):
    h, w = src.shape
    parallel for ty in range(h // 32):
        for tx in range(w // 32):
            tile = [f32(0)] * 1024
            parallel for i in range(1024): tile[i] = src[ty * 32 + i // 32, tx * 32 + i % 32]
            total, top = f32(0), i32(-1)
            parallel for i in range(1024):
                total += tile[i]
                top = max(top, i32(tile[i]))
            totals[ty * (w // 32) + tx] = total
            most[ty * (w // 32) + tx] = top
            parallel for i in range(1024):
                y, x = i // 32, i % 32
                left = tile[y * 32 + x - 1] if x > 0 else f32(0)
                dst[ty * 32 + y, tx * 32 + x] = tile[i] + left + total
test "tiles of a picture in shared memory":
    h, w = 96, 160
    src = gpu.array([[f32((y * 17 + x * 5) % 23) for x in range(w)] for y in range(h)])
    dst, totals, most = gpu.zeros((h, w)), gpu.zeros(15), gpu.zeros(15, i32)
    tiles(src, dst, totals, most)
    a, d = src.tolist(), dst.tolist()
    for ty in range(3):
        for tx in range(5):
            square = [float(a[ty * 32 + y][tx * 32 + x]) for y in range(32) for x in range(32)]
            assert float(totals[ty * 5 + tx]) == sum(square) and int(most[ty * 5 + tx]) == int(max(square))
            for y in range(32):
                for x in range(32):
                    left = float(a[ty * 32 + y][tx * 32 + x - 1]) if x > 0 else 0.0
                    assert float(d[ty * 32 + y][tx * 32 + x]) == square[y * 32 + x] + left + sum(square)

@gpu
def meets(a: gpu.Array[i32], r: gpu.Array[i32]):
    parallel for g in range(len(r)):
        part = [i32(0)] * 512
        parallel for i in range(512): part[i // 2] = a[g * 512 + i]       # two rounds write one element: the last one wins, as in ordinary code
        s = i32(0)
        parallel for i in range(256): s += part[i]
        r[g] = s
test "rounds that meet stay in their order":
    a, r = gpu.array([i32(i % 1000) for i in range(5120)]), gpu.zeros(10, i32)
    meets(a, r)
    for g in range(10): assert int(r[g]) == sum([(g * 512 + 2 * i + 1) % 1000 for i in range(256)])

@gpu
def rows(start: gpu.Array[u32], column: gpu.Array[u32], value: gpu.Array[f32], x: gpu.Array[f32], y: gpu.Array[f32]):
    parallel for i in range(len(y)):
        s = f32(0)
        for k in range(int(start[i]), int(start[i + 1])): s += value[k] * x[int(column[k])]
        y[i] = s
@gpu
def pieces(first: gpu.Array[i32], last: gpu.Array[i32], value: gpu.Array[f32], y: gpu.Array[f32], more: int):
    parallel for i in range(len(first)):
        s = f32(1)
        lo = int(first[i])
        for k in range(lo, int(last[i])): s += value[k + more]
        y[i] = s * 2 + f32(i % 3)
def table(rng, n: int, longest: int):
    start, column, value = [u32(0)], [u32(0)] * 0, [f32(0)] * 0
    for i in range(n):
        for k in range(int(rng.bits() % u32(longest + 1))):
            column.append(rng.bits() % u32(n))
            value.append(f32(int(rng.bits() % 9) - 4))
        start.append(u32(len(column)))
    return (start, column, value)
test "rows of different lengths":
    rng = gpu.Random(11)
    for n, longest in [(1, 5), (255, 3), (256, 20), (1000, 0), (1000, 24), (3000, 1), (700, 90), (513, 300)]:
        start, column, value = table(rng, n, longest)
        x = [f32(int(rng.bits() % 21) - 10) for i in range(n)]
        if not column: column, value = [u32(0)], [f32(5)]
        y = gpu.full(n, f32(-1))
        rows(gpu.array(start), gpu.array(column), gpu.array(value), gpu.array(x), y)
        got = y.tolist()
        for i in range(n):
            s = 0.0
            for k in range(int(start[i]), int(start[i + 1])): s += float(value[k]) * float(x[int(column[k])])
            assert float(got[i]) == s, f"{n} rows up to {longest}: row {i}: {got[i]}, not {s}"
test "rows that do not follow one another":
    rng = gpu.Random(12)
    value = [f32(int(rng.bits() % 100)) for i in range(5000)]
    first = [i32(int(rng.bits() % 4000)) for i in range(2000)]
    last = [f + i32(int(rng.bits() % 50)) - 5 for f in first]             # some of them end before they begin
    for more in [0, 7]:
        y = gpu.zeros(2000)
        pieces(gpu.array(first), gpu.array(last), gpu.array(value), y, more)
        got = y.tolist()
        for i in range(2000):
            s = 1.0
            for k in range(int(first[i]), int(last[i])): s += float(value[k + more])
            assert float(got[i]) == s * 2 + i % 3
test "a wrong index in a row is found":
    start, column, value = table(gpu.Random(13), 1000, 20)
    x = [f32(1)] * 1000
    column[5000] = 1000
    said = ""
    try:
        rows(gpu.array(start), gpu.array(column), gpu.array(value), gpu.array(x), gpu.zeros(1000))
        gpu.sync()
    except IndexError as e: said = f"{e} ({e._detail})"                   # the program sees Python's text, the numbers are for the report
    assert said == "list index out of range (index 1000, length 1000)", said
    column[5000] = 3
    said = ""
    start[1000] += 1                                                      # one more than there is
    try:
        rows(gpu.array(start), gpu.array(column), gpu.array(value), gpu.array(x), gpu.zeros(1000))
        gpu.sync()
    except IndexError as e: said = f"{e} ({e._detail})"                   # the program sees Python's text, the numbers are for the report
    assert said.startswith("list index out of range (index ") and str(len(value)) in said, said

@gpu
def steps(xs: gpu.Array[f32], out: gpu.Array[i32], limit: int):
    parallel for i in range(len(xs)):
        a, n, last = xs[i], 0, f32(0)
        while n < limit and a * a <= 100.0:
            last = a
            a = a * 1.5 + 1.0
            n += 1
        out[i] = i32(n * 1000) + i32(last)
@gpu
def twice(xs: gpu.Array[f32], out: gpu.Array[i32]):
    parallel for i in range(len(xs)):
        a, all = xs[i], 0
        for j in range(3):
            n = 0
            while n < 9 and a < 50.0:
                a = a * 1.25 + 1.0
                n += 1
            all = all * 100 + n
            a = a - 30.0                                                  # the next loop goes on with what this one left
        out[i] = i32(all)
test "loops that end at their own moment":
    xs = [f32(i % 97) / 8 - 2 for i in range(3000)]
    for limit in [0, 1, 3, 4, 5, 6, 40]:
        out = gpu.zeros(3000, i32)
        steps(gpu.array(xs), out, limit)
        got = out.tolist()
        for i in range(3000):
            a, n, last = xs[i], 0, f32(0)
            while n < limit and a * a <= 100.0:
                last = a
                a = a * f32(1.5) + f32(1.0)
                n += 1
            assert int(got[i]) == n * 1000 + int(last), f"{limit} {i}: {got[i]}"
    out = gpu.zeros(3000, i32)
    twice(gpu.array(xs), out)
    got = out.tolist()
    for i in range(3000):
        a, all = xs[i], 0
        for j in range(3):
            n = 0
            while n < 9 and a < f32(50.0):
                a = a * f32(1.25) + f32(1.0)
                n += 1
            all = all * 100 + n
            a = a - f32(30.0)
        assert int(got[i]) == all, f"{i}: {got[i]}, not {all}"

@gpu
def by_hand(a: gpu.Array2[f32], b: gpu.Array2[f32], c: gpu.Array2[f32], n: int, m: int, inner: int):
    parallel for i in range(n):
        for j in range(m):
            s = 0.0
            for k in range(inner): s += a[i, k] * b[k, j]
            c[i, j] = s
def check_product(a, b, c, n: int, m: int, inner: int):
    x, y, r = a.tolist(), b.tolist(), c.tolist()
    for i in range(0, n, 7):
        for j in range(0, m, 5):
            s = 0.0
            for k in range(inner): s += float(x[i][k]) * float(y[k][j])
            assert float(r[i][j]) == s, f"{n} {inner} {m}: {i} {j}"
test "three loops that multiply matrices":
    rng = gpu.Random(5)
    def matrix(n: int, m: int): return gpu.array([[f32(int(rng.bits() % 9) - 4) for j in range(m)] for i in range(n)])
    # whole products, and loops over a part of larger matrices
    for n, inner, m, more in [(128, 64, 96, 0), (130, 33, 250, 0), (64, 8, 64, 0), (100, 40, 90, 3)]:
        a, b, c = matrix(n + more, inner + more), matrix(inner + more, m + more), gpu.zeros((n + more, m + more))
        by_hand(a, b, c, n, m, inner)
        check_product(a, b, c, n, m, inner)
        if more > 0: assert c[n, 0] == 0 and c[0, m] == 0
test "a product into one of its own matrices stays a loop":
    # every iteration reads what others write: the compiler cannot see it, and a product with blocks would hide it
    a = gpu.array([[f32(1 if i == j else 0) for j in range(80)] for i in range(80)])
    b = gpu.array([[f32(i + j) for j in range(80)] for i in range(80)])
    c = gpu.zeros((80, 80))
    by_hand(a, b, c, 80, 80, 80)
    assert c.tolist() == b.tolist()
    said = ""
    try:
        by_hand(a, b, c, 81, 80, 80)
        gpu.sync()
    except IndexError as e: said = str(e)
    assert said != "", "a row that is not there"

@gpu
def own_zero(a: gpu.Array2[f32], b: gpu.Array2[f32], c: gpu.Array2[f32]):
    # the name f32 is somebody else's here, so these loops are no product
    f32 = 2
    n, m = c.shape
    inner = a.shape[1]
    parallel for i in range(n):
        for j in range(m):
            s = 0.0
            for k in range(inner): s += b[k, j] * a[i, k]
            c[i, j] = s + f32 - 2
test "loops that only look like a product":
    a = gpu.array([[f32(i % 5 + j % 3) for j in range(70)] for i in range(66)])
    b = gpu.array([[f32(i % 4 - j % 6) for j in range(90)] for i in range(70)])
    c = gpu.zeros((66, 90))
    own_zero(a, b, c)
    check_product(a, b, c, 66, 90, 70)

# ---- a thread that calculates several neighbours reads every number only once (RUN in compiler/src/gpu/glsl.rs)
@gpu
def cells(old: gpu.Array2[u8], new: gpu.Array2[u8]):
    h, w = old.shape
    parallel for y in range(h):
        up, down = (y + h - 1) % h, (y + 1) % h
        for x in range(w):
            l, r = (x + w - 1) % w, (x + 1) % w
            n = int(old[up, l]) + int(old[up, x]) + int(old[up, r]) + int(old[y, l]) + int(old[y, r]) + int(old[down, l]) + int(old[down, x]) + int(old[down, r])
            new[y, x] = u8(1) if n == 3 or (n == 2 and old[y, x] == 1) else u8(0)
test "cells and those around them, round the edges":
    rng = gpu.Random(3)
    for h, w in [(3, 7), (5, 8), (9, 9), (4, 15), (6, 16), (3, 255), (3, 256), (4, 257), (5, 300), (2, 2100), (640, 900)]:
        old = [[int(rng.bits() % 3) // 2 for x in range(w)] for y in range(h)]
        a, c = gpu.array([[u8(v) for v in row] for row in old]), gpu.zeros((h, w), u8)
        cells(a, c)
        got = c.tolist()
        for y in range(0, h, 1 if h < 20 else 37):
            for x in range(w):
                n = 0
                for dy in range(-1, 2):
                    for dx in range(-1, 2):
                        if dy != 0 or dx != 0: n += old[(y + dy) % h][(x + dx) % w]
                assert int(got[y][x]) == (1 if n == 3 or (n == 2 and old[y][x] == 1) else 0), f"{h} {w}: {y} {x}"
@gpu
def smooth(a: gpu.Array2[f32], c: gpu.Array2[f32]):
    h, w = a.shape
    weights = [f32(1), f32(2), f32(1)]
    parallel for y in range(1, h - 1):
        for x in range(1, w - 1):
            s = 0.0
            for dy in range(3):
                for dx in range(3): s += a[y + dy - 1, x + dx - 1] * weights[dy] * weights[dx]
            c[y, x] = s
@gpu
def smooth_f64(a: gpu.Array2[f64], c: gpu.Array2[f64]):
    h, w = a.shape
    parallel for y in range(1, h - 1):
        for x in range(1, w - 1): c[y, x] = a[y, x] * 4.0 - a[y - 1, x] - a[y + 1, x] - a[y, x - 1] - a[y, x + 1]
test "every number and those around it":
    for h, w in [(3, 9), (4, 10), (3, 11), (7, 17), (4, 258), (5, 266), (3, 2060), (500, 700)]:
        old = [[(x * 7 + y * 13 + x * y) % 32 for x in range(w)] for y in range(h)]
        a, c = gpu.array([[f32(v) for v in row] for row in old]), gpu.full((h, w), f32(-1))
        d, e = gpu.array([[f64(v) for v in row] for row in old]), gpu.full((h, w), -1.0)
        smooth(a, c)
        smooth_f64(d, e)
        got, more = c.tolist(), e.tolist()
        for y in range(0, h, 1 if h < 20 else 31):
            for x in range(w):
                if y == 0 or x == 0 or y == h - 1 or x == w - 1:
                    assert got[y][x] == -1 and more[y][x] == -1
                    continue
                s = 0
                for dy in range(-1, 2):
                    for dx in range(-1, 2): s += old[y + dy][x + dx] * (2 - abs(dy)) * (2 - abs(dx))
                assert float(got[y][x]) == s, f"{h} {w}: {y} {x}"
                assert more[y][x] == 4 * old[y][x] - old[y - 1][x] - old[y + 1][x] - old[y][x - 1] - old[y][x + 1], f"{h} {w}: {y} {x}"
@gpu
def in_a_row(a: gpu.Array[i32], b: gpu.Array[i32], c: gpu.Array[i32]):
    n = len(a)
    parallel for i in range(2, n - 2):
        s = a[i - 2] + a[i - 1] * 3 + a[i] * 5 + a[i + 1] * 7 + a[i + 2]
        big = a[i - 1] > a[i + 1]
        if a[i] > a[i + 1]:
            s += a[i + 2]
            if big and a[i - 2] < 50: s = s * 2 - a[i - 1]
        elif a[i] == a[i - 1]: s -= 1000
        # c is written and read: only a and b may be remembered
        c[i] = c[i] * 2 + s + (b[i + 1] if a[i] > 40 else b[i - 1])
@gpu
def round_the_ends(a: gpu.Array[i32], c: gpu.Array[i32]):
    n = len(a)
    parallel for i in range(n): c[i] = a[(i + n - 1) % n] * 100 + a[i] * 10 + a[(i + 1) % n] + a[(i + 2) % n]
@gpu
def too_far(a: gpu.Array[i32], c: gpu.Array[i32]):
    parallel for i in range(len(a)): c[i] = a[i] + a[i + 1] + a[i + 2] + a[i + 3]
test "neighbours in a row, with conditions":
    for n in [5, 8, 11, 12, 13, 40, 255, 256, 263, 264, 2047, 2060, 5000, 300007]:
        old, more = [(i * 37 + i // 5) % 90 for i in range(n)], [(i * 11) % 1000 for i in range(n)]
        a, b, c = gpu.array([i32(v) for v in old]), gpu.array([i32(v) for v in more]), gpu.array([i32(i % 9) for i in range(n)])
        in_a_row(a, b, c)
        got = c.tolist()
        for i in range(n):
            if i < 2 or i >= n - 2:
                assert got[i] == i % 9
                continue
            s = old[i - 2] + old[i - 1] * 3 + old[i] * 5 + old[i + 1] * 7 + old[i + 2]
            if old[i] > old[i + 1]:
                s += old[i + 2]
                if old[i - 1] > old[i + 1] and old[i - 2] < 50: s = s * 2 - old[i - 1]
            elif old[i] == old[i - 1]: s -= 1000
            assert got[i] == i % 9 * 2 + s + (more[i + 1] if old[i] > 40 else more[i - 1]), f"{n}: {i}"
        round_the_ends(a, c)
        got = c.tolist()
        for i in range(n): assert got[i] == old[i - 1] * 100 + old[i] * 10 + old[(i + 1) % n] + old[(i + 2) % n], f"{n}: {i}"
        said = ""
        try:
            too_far(a, c)
            gpu.sync()
        except IndexError as e: said = str(e)
        assert said != "", f"{n}: the last ones read behind the end"
@gpu
def in_space(a: gpu.Array3[f32], c: gpu.Array3[f32]):
    p, h, w = a.shape
    parallel for z in range(1, p - 1):
        for y in range(1, h - 1):
            for x in range(1, w - 1): c[z, y, x] = a[z, y, x] * 6.0 - a[z - 1, y, x] - a[z + 1, y, x] - a[z, y - 1, x] - a[z, y + 1, x] - a[z, y, x - 1] - a[z, y, x + 1]
test "neighbours in space":
    for p, h, w in [(3, 4, 12), (4, 5, 270), (20, 60, 300)]:
        def f(z: int, y: int, x: int) -> int: return (x * 3 + y * 5 + z * 7 + x * y * z) % 64
        a, c = gpu.array([[[f32(f(z, y, x)) for x in range(w)] for y in range(h)] for z in range(p)]), gpu.zeros((p, h, w))
        in_space(a, c)
        got = c.tolist()
        for z in range(1, p - 1):
            for y in range(1, h - 1):
                for x in range(1, w - 1):
                    s = f(z, y, x) * 6 - f(z - 1, y, x) - f(z + 1, y, x) - f(z, y - 1, x) - f(z, y + 1, x) - f(z, y, x - 1) - f(z, y, x + 1)
                    assert float(got[z][y][x]) == s, f"{z} {y} {x}"

# ---- zeros are written only where somebody sees them (cyg_blank in std/gpu.h)
@gpu
def every_place(a: gpu.Array[i32], c: gpu.Array[i32]):
    parallel for i in range(len(c)): c[i] = a[i] + 1
@gpu
def every_third(c: gpu.Array[i32]):
    parallel for i in range(len(c) // 3): c[i * 3] = i32(7)
@gpu
def add_to(c: gpu.Array[i32]):
    parallel for i in range(len(c)): c[i] += 5
test "new arrays of zeros are zeros for everybody":
    for n in [10, 16383, 16384, 40000, 300000]:
        a = gpu.array([i32(i % 100) for i in range(n)])
        # so that memory which is not 0 waits to be used again
        for k in range(12):
            old = gpu.zeros(n, i32)
            every_place(a, old)
        c = gpu.zeros(n, i32)
        every_place(a, c)
        assert [int(x) for x in c.tolist()] == [i % 100 + 1 for i in range(n)]
        c = gpu.zeros(n, i32)
        every_third(c)
        assert [int(x) for x in c.tolist()] == [7 if i % 3 == 0 and i // 3 < n // 3 else 0 for i in range(n)]
        c = gpu.zeros(n, i32)
        add_to(c)
        add_to(c)
        assert [int(x) for x in c.tolist()] == [10] * n
        c = gpu.zeros(n, i32)
        assert [int(x) for x in c.tolist()] == [0] * n
        # ordinary code writes first, and in between
        c = gpu.zeros(n, i32)
        c[3] = i32(40)
        add_to(c)
        assert c[3] == 45 and c[4] == 5
        c[4] = i32(1)
        add_to(c)
        assert c[3] == 50 and c[4] == 6 and c[n - 1] == 10
        c = gpu.zeros(n, i32)
        assert c[n - 1] == 0
        every_third(c)
        assert c[0] == 7 and c[1] == 0 and int(c.sum()) == n // 3 * 7
        c = gpu.zeros(n, i32)
        for x in c: assert x == 0
        d = gpu.zeros((n, 2), i32)
        assert int(d.sum()) == 0

# x / sqrt(d) is one operation on some cards
@gpu
def by_root(d: gpu.Array[f32], one: gpu.Array[f32], some: gpu.Array[f32], exact: gpu.Array[float]):
    parallel for i in range(len(d)):
        one[i] = 1.0 / gpu.sqrt(d[i])
        some[i] = d[i] * 3.0 / gpu.sqrt(d[i] + 1.0)
        exact[i] = 1.0 / gpu.sqrt(float(d[i]))
test "a number divided by a root":
    ds = [f32((i + 1) ** 3) / 700.0 for i in range(3000)] + [f32(1e-30), f32(1e30), f32(1), f32(4)]
    n = len(ds)
    one, some, exact = gpu.zeros(n), gpu.zeros(n), gpu.zeros(n, float)
    by_root(gpu.array(ds), one, some, exact)
    for i in range(n):
        d = float(ds[i])
        assert abs(float(one[i]) * d ** 0.5 - 1) < 5e-7
        assert abs(float(some[i]) / (d * 3 / (d + 1) ** 0.5) - 1) < 1e-6
        assert abs(float(exact[i]) * d ** 0.5 - 1) < 1e-14

# ---- an index that the program itself keeps small is looked at once; counters of a block that cannot overflow are not looked at
@gpu
def tally(keys: gpu.Array[u32], hist: gpu.Array[u32], many: gpu.Array[int], by: int):
    parallel for i in range(len(keys)):
        hist[keys[i] % 256] += 1
        k = int(keys[i]) & 15
        many[k * 3 + min(int(keys[i] % 7), 2)] += by
@gpu
def tally_one(keys: gpu.Array[u32], hist: gpu.Array[u32], by: u32):
    parallel for i in range(len(keys)): hist[keys[i] % 256] += by
test "counting with limited indices":
    rng = gpu.Random(3)
    for n in [1, 300, 5000, 200000]:
        ks = [rng.bits() for i in range(n)]
        for size in [256, 1500]:
            hist, many = gpu.zeros(size, u32), gpu.zeros(48, int)
            tally(gpu.array(ks), hist, many, 1 << 40)
            want, more = [0] * size, [0] * 48
            for k in ks:
                want[int(k) % 256] += 1
                more[(int(k) & 15) * 3 + min(int(k) % 7, 2)] += 1 << 40
            assert [int(x) for x in hist.tolist()] == want
            assert many.tolist() == more
test "a list that is too short for a limited index, and a counter that is full":
    # all keys below 100: right, although the condition in front of the loop does not hold
    few = gpu.array([u32(i % 100) for i in range(5000)])
    hist = gpu.zeros(100, u32)
    tally_one(few, hist, u32(1))
    assert [int(x) for x in hist.tolist()] == [50] * 100
    wrong = gpu.array([u32(i % 101) for i in range(5000)])
    said = ""
    try:
        tally_one(wrong, hist, u32(1))
        gpu.sync()
    except IndexError as e: said = f"{e} ({e._detail})"   # the program sees Python's text, the numbers are for the report
    assert said == "list index out of range (index 100, length 100)", said
    # small steps, but the list is nearly full: the sum of the blocks says it
    full = gpu.zeros(256, u32)
    full[7] = u32(4294967290)
    said = ""
    try:
        tally_one(gpu.array([u32(7) for i in range(5000)]), full, u32(1))
        gpu.sync()
    except OverflowError as e: said = "full"
    assert said == "full"
    # large steps are looked at in the block, too
    full = gpu.zeros(256, u32)
    said = ""
    try:
        tally_one(gpu.array([u32(7) for i in range(5000)]), full, u32(4000000))
        gpu.sync()
    except OverflowError as e: said = "full"
    assert said == "full"

# A quotient and a rest of t + s tell the round as well as those of t do, when s is the same for all rounds: each of these turns blocks of 128 x 16 numbers around
@gpu
def turned(a: gpu.Array[f32], r: gpu.Array[f32]):
    parallel for g in range(len(r) // 2048):
        x = [f32(0)] * 2048
        parallel for t in range(256):
            for k in range(4):
                h, i = t // 32, t % 32 * 4 + k
                x[i * 16 + h] = a[g * 2048 + h * 128 + i]
        parallel for t in range(256):
            for k in range(4):
                h, i = (t + 256) // 32, (t + 256) % 32 * 4 + k
                x[i * 16 + h] = a[g * 2048 + h * 128 + i]
        parallel for j in range(2048): r[g * 2048 + j] = x[j]
@gpu
def turned_in_goes(a: gpu.Array[f32], r: gpu.Array[f32]):
    parallel for g in range(len(r) // 2048):
        x = [f32(0)] * 2048
        for go in range(2):
            parallel for t in range(256):
                for k in range(4):
                    h, i = (t + go * 256) // 32, (go * 256 + t) % 32 * 4 + k
                    x[i * 16 + h] = a[g * 2048 + h * 128 + i]
        parallel for j in range(2048): r[g * 2048 + j] = x[j]
@gpu
def turned_from(a: gpu.Array[f32], r: gpu.Array[f32]):
    parallel for g in range(len(r) // 2048):
        x = [f32(0)] * 2048
        parallel for t in range(512):
            for k in range(4):
                h, i = (t + 512) // 32 - 16, (t + 512) % 32 * 4 + k
                x[i * 16 + h] = a[g * 2048 + h * 128 + i]
        parallel for j in range(2048): r[g * 2048 + j] = x[j]
# two different shifts: nothing is known then, and the result has to be right all the same
@gpu
def turned_unknown(a: gpu.Array[f32], r: gpu.Array[f32]):
    parallel for g in range(len(r) // 2048):
        x = [f32(0)] * 2048
        parallel for t in range(512):
            for k in range(4):
                h, i = (t + 32) // 32 - 1, (t + 64) % 32 * 4 + k
                x[i * 16 + h] = a[g * 2048 + h * 128 + i]
        parallel for j in range(2048): r[g * 2048 + j] = x[j]
test "quotients and rests of a shifted variable":
    a = [f32(i * 7 % 1009) for i in range(3 * 2048)]
    want = [float(a[g * 2048 + h * 128 + i]) for g in range(3) for i in range(128) for h in range(16)]
    for k, f in enumerate([turned, turned_in_goes, turned_from, turned_unknown]):
        r = gpu.zeros(len(a))
        f(gpu.array(a), r)
        assert [float(x) for x in r.tolist()] == want, f"way {k}"
