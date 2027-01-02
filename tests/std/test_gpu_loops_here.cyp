# Arrays of the module gpu in ordinary parallel loops: every round has elements of its own
import gpu
def square(n: int) -> list[int]:
    a, b = gpu.zeros(n, i32), gpu.zeros((n, 4), i32)
    parallel for i in range(n): a[i] = i32(i * i)
    parallel for y in range(n):
        for x in range(4): b[y, x] = a[y] + i32(x)
    parallel for y in range(n): b[y, 1] *= 2
    parallel for x in range(4):
        for y in range(n): b[y, x] += 1
    return [sum([int(v) for v in row]) for row in b.tolist()]
test "one element for each round":
    want = [4 * i * i + 6 + i * i + 1 + 4 for i in range(500)]
    assert square(500) == want
    old = gpu.use(False)
    assert square(500) == want
    gpu.use(old)

pixels = [(0.1 * i, 0.2, 0.3, 1.0 if i % 3 else 0.0) for i in range(300)]
def light(i: int) -> float:                     # what a drawing function may call is an ordinary function, too
    if pixels[i][3] < 0.5: gpu.discard()
    return pixels[i][0] * 2 + float(gpu.fwidth(f32(1.0)))
test "a drawing function in a parallel loop":
    out = [0.0] * 300
    parallel for i in range(300): out[i] = light(i)
    assert out == [light(i) for i in range(300)]

def turned(a: gpu.ndarray[f32, tuple[int]], b: gpu.ndarray[f32, tuple[int]]):
    n = len(a)
    parallel for i in range(n): a[i] = b[n - 1 - i] + f32(1)
def turned_first(a: gpu.ndarray[f32, tuple[int]], rows: list[gpu.ndarray[f32, tuple[int]]]):
    n = len(a)
    parallel for i in range(n): a[i] = rows[0][n - 1 - i] + f32(1)
def below(a: gpu.ndarray[f32, tuple[int]], first: int):
    parallel for i in range(first, len(a)): a[i] = f32(i)
test "two names for one memory, and places below 0":
    want = [f32(0)] * 1000
    for i in range(1000): want[i] = want[999 - i] + f32(1)
    for k in range(40):
        a, b, c = gpu.zeros(1000), gpu.zeros(1000), gpu.zeros(1000)
        turned(a, a)                            # runs in order: the result is that of the ordinary loop
        assert a.tolist() == want
        turned_first(b, [b])
        assert b.tolist() == want
        turned(c, a)
        assert c.tolist() == [x + f32(1) for x in reversed(want)]
        d = gpu.zeros(8)
        below(d, -4)
        assert d.tolist() == [f32(i) for i in range(8)]
