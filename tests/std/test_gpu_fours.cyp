# Neighbours that a block moves four at a time (compiler/src/gpu/fours.rs), and lists in two halves (team.rs): every loop runs on the card and on the processor.
# The sizes are multiples of four and not, because the text for NVIDIA's cards has both ways.
import gpu
import random

gpu._all(True)

def both(f):
    old = gpu.use(True)
    a = f()
    gpu.use(False)
    b = f()
    gpu.use(old)
    return (a, b)
def same(f):
    a, b = both(f)
    assert a == b

random.seed(11)
def numbers(n: int) -> list[f32]: return [f32(random.randint(-9, 9)) * f32(0.25) for i in range(n)]

# through the memory of a block, with a turn: rows become columns
@gpu
def turned(a, r):
    n, m = a.shape
    parallel for ti in range((n + 31) // 32):
        for tj in range((m + 31) // 32):
            x = [f32(0)] * 1024
            parallel for t in range(256):
                for q in range(4):
                    i, j = ti * 32 + t // 8, tj * 32 + t % 8 * 4 + q
                    x[t * 4 + q] = a[i, j] if i < n and j < m else f32(0)
            parallel for t in range(256):
                for q in range(4):
                    i, j = ti * 32 + t % 8 * 4 + q, tj * 32 + t // 8
                    if i < n and j < m: r[j, i] = x[(t % 8 * 4 + q) * 32 + t // 8]
test "rows and columns change places, for lengths that are a multiple of four and others":
    for n, m in [(32, 32), (64, 40), (33, 64), (64, 33), (7, 5), (1, 1), (100, 36), (35, 35)]:
        xs = numbers(n * m)
        def go() -> list[list[f32]]:
            r = gpu.zeros((m, n))
            turned(gpu.array(xs).reshape((n, m)), r)
            return r.tolist()
        same(go)

# two halves of one list: while a thread reads one, others write the other
@gpu
def halves(a, r, rounds: int):
    parallel for b in range(r.shape[0] // 256):
        x, s = [f32(0)] * 2048, [f32(0)] * 1024
        parallel for t in range(256):
            for q in range(4):
                x[t * 4 + q] = a[b * 1024 + t * 4 + q]
                s[t * 4 + q] = f32(0)
        for k in range(rounds):
            half = k % 2
            parallel for t in range(256):
                for q in range(4): s[t * 4 + q] += x[half * 1024 + (t * 4 + q + 5) % 1024]
            parallel for t in range(256):
                for q in range(4): x[(1 - half) * 1024 + t * 4 + q] = s[t * 4 + q] * f32(0.5)
        parallel for t in range(256): r[b * 256 + t] = s[t * 4] + s[t * 4 + 1] - s[t * 4 + 2] - s[t * 4 + 3]
# ... but here both loops use the same half
@gpu
def one_half(a, r, rounds: int):
    parallel for b in range(r.shape[0] // 256):
        x, s = [f32(0)] * 2048, [f32(0)] * 1024
        parallel for t in range(256):
            for q in range(4):
                x[t * 4 + q] = a[b * 1024 + t * 4 + q]
                s[t * 4 + q] = f32(0)
        for k in range(rounds):
            half = k % 2
            parallel for t in range(256):
                for q in range(4): s[t * 4 + q] += x[(t * 4 + q + 5) % 1024 + half * 0]
            parallel for t in range(256):
                for q in range(4): x[half * 0 + t * 4 + q] = s[t * 4 + q] * f32(0.5)
        parallel for t in range(256): r[b * 256 + t] = s[t * 4] + s[t * 4 + 1] - s[t * 4 + 2] - s[t * 4 + 3]
# ... and here the halves are not as far from each other as they are long
@gpu
def nearly(a, r, rounds: int):
    parallel for b in range(r.shape[0] // 256):
        x, s = [f32(0)] * 2048, [f32(0)] * 1024
        parallel for t in range(256):
            for q in range(4):
                x[t * 4 + q] = a[b * 1024 + t * 4 + q]
                s[t * 4 + q] = f32(0)
        for k in range(rounds):
            half = k % 2
            parallel for t in range(256):
                for q in range(4): s[t * 4 + q] += x[half * 1020 + t * 4 + q]
            parallel for t in range(256):
                for q in range(4): x[(1 - half) * 1020 + t * 4 + q] = s[t * 4 + q] * f32(0.5)
        parallel for t in range(256): r[b * 256 + t] = s[t * 4] + s[t * 4 + 1] - s[t * 4 + 2] - s[t * 4 + 3]
test "two halves of a list in turn, and others that are not halves":
    xs = numbers(3 * 1024)
    for rounds in [0, 1, 2, 7]:
        def one() -> list[f32]:
            r = gpu.zeros((768,))
            halves(gpu.array(xs), r, rounds)
            return r.tolist()
        def two() -> list[f32]:
            r = gpu.zeros((768,))
            one_half(gpu.array(xs), r, rounds)
            return r.tolist()
        def three() -> list[f32]:
            r = gpu.zeros((768,))
            nearly(gpu.array(xs), r, rounds)
            return r.tolist()
        same(one)
        same(two)
        same(three)

# only some of the threads have something to do; and the four do not always lie together, or not at a multiple of four
@gpu
def some(a, r, by: int, off: int):
    n = a.shape[0]
    parallel for b in range(r.shape[0] // 400):
        x = [f32(0)] * 400
        parallel for t in range(100):
            for q in range(4):
                i = b * 100 + t * 4 * by + q * by + off
                x[t * 4 + q] = a[i] if i < n else f32(-1)
        parallel for t in range(100):
            for q in range(4): r[b * 400 + t * 4 + q] = x[(t * 4 + q + 1) % 400] + x[t * 4 + 3 - q]
test "fewer rounds than threads, steps, and places in between":
    xs = numbers(3001)
    for by, off in [(1, 0), (1, 1), (1, 3), (2, 0), (3, 2), (4, 4)]:
        def go() -> list[f32]:
            r = gpu.zeros((1200,))
            some(gpu.array(xs), r, by, off)
            return r.tolist()
        same(go)

# a limit in the middle of four, and a wrong place is still reported
@gpu
def limited(a, r, limit: int):
    parallel for b in range(r.shape[0] // 1024):
        x = [f32(0)] * 1024
        parallel for t in range(256):
            for q in range(4): x[t * 4 + q] = a[b * 1024 + t * 4 + q] if t * 4 + q < limit else f32(7)
        parallel for t in range(256):
            for q in range(4): r[b * 1024 + t * 4 + q] = x[t * 4 + q]
test "limits in the middle of four, and places that do not exist":
    xs = numbers(2048)
    for limit in [0, 1, 2, 4, 6, 1021, 1024, 5000]:
        def go() -> list[f32]:
            r = gpu.zeros((2048,))
            limited(gpu.array(xs), r, limit)
            return r.tolist()
        same(go)
    def wrong() -> str:
        r = gpu.zeros((2048,))
        try:
            limited(gpu.array(xs[:2046]), r, 2000)
            return f"nothing, {r[0]}"      # the card says it when the result is read
        except IndexError as e: return f"{e} ({e._detail})"   # the text is Python's, the numbers are for the report
    a, b = both(wrong)
    assert a == b == "list index out of range (index 2046, length 2046)", a

# the products themselves: every shape of block, whatever the card would choose. (Cards without blocks never get these two loops: there the memory of the block would belong to
# every single thread. They calculate a @ b in another way.)
test "products with every kind of blocks":
    for n, m, inner in [(208, 128, 16), (209, 132, 24), (13, 9, 5), (1, 1, 1), (130, 260, 8), (64, 64, 0), (37, 50, 33)]:
        xs, ys = numbers(n * inner), numbers(inner * m)
        want = [[f32(0)] * m for i in range(n)]
        for i in range(n):
            for j in range(m):
                s = f32(0)
                for k in range(inner): s += xs[i * inner + k] * ys[k * m + j]
                want[i][j] = s
        a, b = gpu.array(xs).reshape((n, inner)), gpu.array(ys).reshape((inner, m))
        assert (a @ b).tolist() == want
        for card in [True, False]:
            if card and not gpu._teams(): continue
            old = gpu.use(card)
            for kind in range(7):
                r = gpu.zeros((n, m))
                if kind == 0: gpu._oblongs(a, b, r)
                elif kind == 1: gpu._squares(a, b, r)
                elif kind == 2: gpu._grid(a, b, r, 10, 8, 8)
                elif kind == 3: gpu._grid(a, b, r, 5, 8, 16)
                elif kind == 4: gpu._grid(a, b, r, 6, 4, 16)
                elif kind == 5: gpu._grid(a, b, r, 4, 4, 16)
                else: gpu._grid(a, b, r, 2, 4, 16)
                assert r.tolist() == want, f"{n} x {m}, {inner}, {kind}"
            gpu.use(old)
