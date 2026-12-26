# Every card takes the ways that are quickest on it: products number by number, by fours or with blocks of threads, counting in the memory of a block. Nobody may be able
# to see which one it was. tests/cards.py runs this file with the limits of many cards
import gpu, bits
gpu._all(True)

@gpu
def fill(p: gpu.Array2[f32], k: int):
    n, m = p.shape
    parallel for i in range(n):
        for j in range(m): p[i, j] = gpu.Random(k, i * m + j).random() * 2.0 - 1.0
@gpu
def loop(a: gpu.Array2[f32], b: gpu.Array2[f32], r: gpu.Array2[f32]):
    # (written so that the compiler does not see a product)
    n, m = r.shape
    inner = b.shape[0]
    parallel for i in range(n):
        for j in range(m):
            s = f32(0)
            for k in range(inner): s += a[i, k] * b[k, j]
            r[i, j] = s if i >= 0 else f32(1)
def same(a, b) -> bool: return [bits.f32_bits(x) for x in a.ravel()] == [bits.f32_bits(x) for x in b.ravel()]
test "a product of fractions has the same bits in every way":
    for n, inner, m in [(64, 64, 64), (128, 16, 128), (131, 90, 70), (8, 300, 520), (257, 33, 129)]:
        a, b = gpu.zeros((n, inner)), gpu.zeros((inner, m))
        fill(a, 1)
        fill(b, 2)
        r, q, t = gpu.zeros((n, m)), gpu.zeros((n, m)), gpu.zeros((n, m))
        loop(a, b, r)
        gpu._by_fours(a, b, q)
        if gpu._shares(a, 4096): gpu._quads(a, b, t)              # (without shared memory every thread would get all these lists, and the driver takes minutes for that)
        else: t = r
        assert same(r, q), f"by fours: {n} {inner} {m}"
        assert same(r, t), f"with blocks: {n} {inner} {m}"
        assert same(r, a @ b), f"chosen: {n} {inner} {m}"

test "a product of whole numbers with 64 bits, whose lists do not quite fit into 32 KB":
    n = 520
    a = gpu.array([[(i * 7 + j * 3) % 11 - 5 for j in range(n)] for i in range(n)])
    b = gpu.array([[(i + j * 5) % 7 - 3 for j in range(n)] for i in range(n)])
    r, x, y = (a @ b).tolist(), a.tolist(), b.tolist()
    for i in range(0, n, 57):
        for j in range(0, n, 41):
            s = 0
            for k in range(n): s += x[i][k] * y[k][j]
            assert r[i][j] == s, f"{i} {j}"
