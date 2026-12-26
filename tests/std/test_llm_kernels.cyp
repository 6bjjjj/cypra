import bits, math, random, simd
import llm.kernels as K

# f16 bits of a number between 0.0001 and 1, with a sign
def half(signed: bool) -> int: return random.randint(1 << 10, 14 << 10) | (random.randint(0, 1) << 15 if signed else 0)
# Random blocks of a type
def blocks(kind: int, cols: int, rows: int) -> list[u8]:
    data = [u8(random.randint(0, 255)) for _ in range(K.row_bytes(kind, cols) * rows)]
    name, block, size = K.type_info(kind)
    def put(at: int, v: int):
        data[at] = u8(v & 255)
        data[at + 1] = u8(v >> 8)
    for b in range(len(data) // size):
        p = b * size
        if kind == K.F32:
            put(p, 0)
            put(p + 2, random.randint(0x3E00, 0x3FFF) | random.randint(0, 1) << 15)
        elif kind == K.F16: put(p, half(True))
        elif kind == K.BF16: put(p, random.randint(0x3E00, 0x3FFF) | random.randint(0, 1) << 15)
        elif kind == K.Q6_K: put(p + 208, half(True))
        else:
            put(p, half(kind != K.Q4_K))
            if kind == K.Q4_K: put(p + 2, half(True))
    return data

# Element c of the row that starts at data[at]: straight from the definition of the format, in double precision
def element(kind: int, data: list[u8], at: int, c: int) -> float:
    def b(i: int) -> int: return int(data[at + i])
    def f16(i: int) -> float: return float(bits.f16_from(u16(b(i) | b(i + 1) << 8)))
    if kind == K.F32: return float(bits.f32_at(data, at + 4 * c))
    if kind == K.F16: return f16(2 * c)
    if kind == K.BF16: return float(bits.bf16_from(bits.u16_at(data, at + 2 * c)))
    if kind == K.Q8_0:
        p, v = c // 32 * 34, b(c // 32 * 34 + 2 + c % 32)
        return f16(p) * (v - 256 if v > 127 else v)
    if kind == K.Q4_0:
        p, k = c // 32 * 18, c % 32
        return f16(p) * ((b(p + 2 + k % 16) >> (4 if k >= 16 else 0) & 15) - 8)
    if kind == K.Q4_K:
        p, k = c // 256 * 144, c % 256
        g = k // 32
        scales = [b(p + 4 + i) for i in range(12)]
        s = scales[g] & 63 if g < 4 else scales[g + 4] & 15 | scales[g - 4] >> 6 << 4
        m = scales[g + 4] & 63 if g < 4 else scales[g + 4] >> 4 | scales[g] >> 6 << 4
        q = b(p + 16 + k // 64 * 32 + k % 32) >> (4 if k % 64 >= 32 else 0) & 15
        return f16(p) * s * q - f16(p + 2) * m
    p, k = c // 256 * 210, c % 256
    n, l = k // 128, k % 128
    low = b(p + n * 64 + l % 64) >> (4 if l >= 64 else 0) & 15
    high = b(p + 128 + n * 32 + l % 32) >> l // 32 * 2 & 3
    s = b(p + 192 + k // 16)
    return f16(p + 208) * (s - 256 if s > 127 else s) * ((low | high << 4) - 32)

kinds = [K.F32, K.F16, K.BF16, K.Q8_0, K.Q4_0, K.Q4_K, K.Q6_K]

test "products and rows of every type":
    random.seed(1)
    for kind in kinds:
        name, block, size = K.type_info(kind)
        for cols, rows, n in [(block, 1, 1), (3 * block, 16, 2), (block * 2, 37, 7), (512, 33, 4), (768, 100, 5), (512, 20, 90)]:
            data = blocks(kind, cols, rows)
            step = K.row_bytes(kind, cols)
            w = [[element(kind, data, r * step, c) for c in range(cols)] for r in range(rows)]
            # whole numbers up to 127 survive the rounding of the input: the product is then exact but for the sums of floats
            x = [f32(random.randint(-127, 127)) for _ in range(n * cols)]
            for i in range(0, n * cols, 32): x[i] = 127
            m, raw = K.make_matrix([cols, rows], kind, data), K.make_matrix([cols, rows], kind, data, lookup=True)
            out, row, row2 = [f32(math.nan)] * (n * rows + 1), [f32(0)] * cols, [f32(0)] * cols
            for r in range(rows):
                m.row(r, row)
                raw.row(r, row2)
                assert row == row2
                for c in range(cols): assert abs(float(row[c]) - w[r][c]) <= 1e-6 * abs(w[r][c]) + (0.0 if kind != K.Q4_K else 1e-6)
            m.mul(x, n, out)
            assert math.isnan(out[n * rows])
            for k in range(n):
                for r in range(rows):
                    exact, size1 = 0.0, 0.0
                    for c in range(cols):
                        v = w[r][c] * float(x[k * cols + c])
                        exact += v
                        size1 += abs(v)
                    assert abs(float(out[k * rows + r]) - exact) <= 3e-6 * size1, name
            again = [f32(0)] * (n * rows)
            raw.mul(x, n, again)
            assert again == out[:n * rows]

test "rounded input":
    random.seed(2)
    cols, rows = 1024, 48
    for kind in [K.Q8_0, K.Q4_K, K.Q6_K]:
        data = blocks(kind, cols, rows)
        m = K.make_matrix([cols, rows], kind, data)
        x = [f32(random.gauss(0.0, 1.0)) for _ in range(cols)]
        out, row = [f32(0)] * rows, [f32(0)] * cols
        m.mul(x, 1, out)
        for r in range(rows):
            m.row(r, row)
            size = math.sqrt(sum(float(v) * float(v) for v in row) * cols)
            assert abs(float(out[r]) - sum(float(a) * float(b) for a, b in zip(row, x))) < 0.01 * size
    zero = K.make_matrix([256, 3], K.Q6_K, blocks(K.Q6_K, 256, 3))
    three = [f32(1)] * 3
    zero.mul([f32(0)] * 256, 1, three)
    assert three == [0.0, 0.0, 0.0]

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return ""
test "wrong sizes":
    m = K.make_matrix([256, 2], K.Q4_K, bytes(288))
    x, out = [f32(0)] * 256, [f32(0)] * 2
    assert fails(lambda: m.mul(x, 2, out)).startswith("ValueError") and fails(lambda: m.mul(x, 1, [f32(0)])).startswith("ValueError")
    assert fails(lambda: m.row(2, x)).startswith("IndexError") and fails(lambda: m.row(0, out)).startswith("ValueError")
    assert fails(lambda: print(K.make_matrix([256, 2], K.Q4_K, bytes(287)))).startswith("ValueError") and fails(lambda: print(K.make_matrix([250, 2], K.Q4_K, bytes(288)))).startswith("ValueError")
    assert fails(lambda: print(K.make_matrix([256, 2], 17, bytes(288)))).startswith("ValueError")
    m.mul(x, 0, out)
    assert str(m) == "Matrix(2 x 256, Q4_K)"

test "vectors":
    random.seed(3)
    for n in [0, 1, 5, 15, 16, 17, 63, 64, 65, 200, 1000]:
        x, y = [f32(random.uniform(-9.0, 9.0)) for _ in range(n + 3)], [f32(random.uniform(-9.0, 9.0)) for _ in range(n + 7)]
        a, b = [float(v) for v in x[3:]], [float(v) for v in y[7:]]
        near = lambda p, q, e: abs(float(p) - q) <= e * (1.0 + abs(q))
        assert near(simd.dot(x, y, 3, 7), sum(p * q for p, q in zip(a, b)), 1e-4) and near(simd.sum(x, 3, n), sum(a), 1e-4)
        z = y.copy()
        simd.axpy(0.5, x, z, 3, 7, n)
        assert z[:7] == y[:7] and all(near(z[7 + k], b[k] + 0.5 * a[k], 1e-6) for k in range(n))
        simd.copy(y, z)
        simd.mul(x, z, 3, 7)
        assert z[:7] == y[:7] and all(near(z[7 + k], b[k] * a[k], 1e-6) for k in range(n))
        simd.copy(y, z)
        simd.add(x, z, 3, 7)
        simd.scale(2.0, z, 7)
        assert z[:7] == y[:7] and all(near(z[7 + k], 2 * (b[k] + a[k]), 1e-6) for k in range(n))
        for f, g in [(simd.exp, lambda v: math.exp(v)), (simd.tanh, lambda v: math.tanh(v)), (simd.gelu, lambda v: 0.5 * v * (1.0 + math.tanh(math.sqrt(2.0 / math.pi) * (v + 0.044715 * v ** 3))))]:
            z = x.copy()
            f(z, 3, None)
            assert z[:3] == x[:3] and all(near(z[3 + k], g(a[k]), 1e-6) for k in range(n))
        if n > 0:
            assert simd.max(x, 3) == max(x[3:]) and simd.argmax(x, 3) == x[3:].index(max(x[3:]))
            z = x.copy()
            K.softmax(z, 3)
            top = max(a)
            total = sum(math.exp(v - top) for v in a)
            assert z[:3] == x[:3] and all(near(z[3 + k], math.exp(a[k] - top) / total, 1e-6) for k in range(n))
            z = x.copy()
            w = [f32(k % 5) for k in range(n)]
            K.rms_norm(z, w, 1e-6, 3)
            f = math.sqrt(sum(v * v for v in a) / n + 1e-6)
            assert z[:3] == x[:3] and all(near(z[3 + k], a[k] / f * (k % 5), 1e-5) for k in range(n))

test "exp and tanh at the edges":
    inf, nan = f32(math.inf), f32(math.nan)
    x = [f32(0), f32(1), f32(-1), f32(88.7), f32(89), f32(-87), f32(-100), f32(-104), inf, -inf, nan]
    y = x.copy()
    simd.exp(x)
    assert x[0] == 1.0 and abs(float(x[3]) / math.exp(float(y[3])) - 1.0) < 3e-7 and x[4] == inf and x[8] == inf and x[9] == 0.0 and x[7] == 0.0 and math.isnan(x[10])
    assert abs(float(x[5]) / math.exp(-87.0) - 1.0) < 3e-7 and abs(float(x[6]) - math.exp(-100.0)) < 2e-45
    simd.tanh(y)
    assert y[0] == 0.0 and y[8] == 1.0 and y[9] == -1.0 and y[3] == 1.0 and math.isnan(y[10]) and abs(float(y[1]) - math.tanh(1.0)) < 1e-7

test "integers, rows and doubles":
    random.seed(4)
    for n in [0, 1, 31, 64, 255, 256, 257, 70000]:
        a, b = [u8(random.randint(0, 255)) for _ in range(n + 1)], [i8(random.randint(-128, 127)) for _ in range(n)]
        assert simd.dot_u8i8(a, b, 1) == sum(int(a[k + 1]) * int(b[k]) for k in range(n))
    assert simd.dot_u8i8([u8(255)] * 300000, [i8(-128)] * 300000) == -255 * 128 * 300000
    xs = [random.random() for _ in range(101)]
    assert abs(simd.dot(xs, xs) - sum(v * v for v in xs)) < 1e-12 and abs(simd.sum(xs, 50) - sum(xs[50:])) < 1e-12
    a = [f32(random.random()) for _ in range(7 * 50)]
    w, out, sums = [f32(random.random()) for _ in range(40)], [f32(0)] * 9, [f32(1)] * 40
    simd.rows_dot(a, 50, 7, w, 40, out, 3, 0, 2)
    assert out[0] == 0.0 and out[1] == 0.0 and all(out[2 + r] == simd.dot(a, w, 3 + 50 * r, 0, 40) for r in range(7))
    simd.rows_sum(w, a, 50, 7, 40, sums, 1, 3)
    for c in range(40): assert abs(float(sums[c]) - 1.0 - sum(float(w[1 + r]) * float(a[3 + r * 50 + c]) for r in range(7))) < 1e-5

# Straight from the definition, in double precision
def attention(q: list[f32], at: int, dim: int, keys: list[f32], values: list[f32], first: int, step: int, lo: int, hi: int, scale: float) -> list[float]:
    s = [scale * sum(float(q[at + c]) * float(keys[first + r * step + c]) for c in range(dim)) for r in range(lo, hi)]
    p = [math.exp(v - max(s)) for v in s]
    return [sum(p[k] * float(values[first + (lo + k) * step + c]) for k in range(hi - lo)) / sum(p) for c in range(dim)]
test "attention":
    random.seed(5)
    def noise(n: int) -> list[f32]: return [f32(random.uniform(-2.0, 2.0)) for _ in range(n)]
    for heads, kv, dim, rows, n in [(2, 1, 8, 70, 3), (4, 2, 16, 200, 20), (3, 3, 5, 9, 1), (8, 1, 32, 300, 2)]:
        keys, values, q, out = noise(rows * kv * dim), noise(rows * kv * dim), noise(n * heads * dim), [f32(9)] * (n * heads * dim)
        lo, hi = [k * 7 % (rows // 2) for k in range(n)], [rows - k % 4 for k in range(n)]
        K.attend(q, n, heads, dim, keys, values, kv, lo, hi, 0.3, out)
        for t in range(n):
            for h in range(heads):
                at = (t * heads + h) * dim
                e = attention(q, at, dim, keys, values, h * kv // heads * dim, kv * dim, lo[t], hi[t], 0.3)
                assert all(abs(float(out[at + c]) - e[c]) < 2e-6 for c in range(dim))
            one = [f32(9)] * (heads * dim)
            K.attend(q[t * heads * dim:], 1, heads, dim, keys, values, kv, lo[t:], hi[t:], 0.3, one)
            assert one == out[t * heads * dim:(t + 1) * heads * dim]      # the same bits, alone or together
    x, out = noise(16), [f32(9)] * 8
    K.attend(x, 1, 2, 4, x, x, 1, [2], [2], 1.0, out)
    assert out == [f32(0)] * 8
    assert fails(lambda: K.attend(x, 1, 2, 4, x, x, 1, [0], [5], 1.0, out)).startswith("IndexError") and fails(lambda: K.attend(x, 2, 2, 4, x, x, 1, [0, 0], [1, 1], 1.0, out)).startswith("ValueError")

# The results are the same bits on every processor
test "checksums":
    random.seed(6)
    def sum_of(x: list[f32]) -> int:
        h = 0x4bf29ce484222325
        for v in x: h = (h ^ int(bits.f32_bits(v))) *% 1099511628211
        return h & 0xffffffff
    seen: list[int] = []
    for kind in kinds:
        cols, rows, n = 768, 35, 7
        m, x, out = K.make_matrix([cols, rows], kind, blocks(kind, cols, rows)), [f32(random.uniform(-3.0, 3.0)) for _ in range(cols * n)], [f32(0)] * (rows * n)
        m.mul(x, n, out)
        seen.append(sum_of(out))
    x = [f32(random.uniform(-9.0, 9.0)) for _ in range(30011)]
    for f in [simd.exp, simd.tanh, simd.gelu, simd.softmax]:
        y = x.copy()
        f(y, 3, None)
        seen.append(sum_of(y))
    y = x.copy()
    K.gelu(y, 3)
    assert sum_of(y) == seen[-2]
    edge = [f32(-105.0 + k * 0.0503) for k in range(4000)]
    simd.exp(edge)
    seen += [sum_of(edge), sum_of([simd.dot(x, x, 0, 1), simd.sum(x), f32(simd.dot([float(v) for v in x], [float(v) for v in x], 1))])]
    assert seen == [712760471, 1665929675, 3475981045, 1707630807, 3654568946, 3991098028, 1060015145, 1632536883, 2231554297, 1503722687, 584653353, 4231190572, 3216827347]

test "ranges are checked":
    x, y = [f32(1)] * 10, [f32(2)] * 5
    assert fails(lambda: print(simd.dot(x, y, 0, 0, 6))).startswith("IndexError") and fails(lambda: print(simd.dot(x, y, -1))).startswith("IndexError")
    assert fails(lambda: print(simd.sum(x, 11))).startswith("IndexError") and fails(lambda: print(simd.sum(x, 3, -2))).startswith("IndexError")
    assert fails(lambda: simd.axpy(1.0, x, y, 6, 0, 5)).startswith("IndexError") and fails(lambda: simd.exp(x, 9223372036854775807, 9223372036854775807)).startswith("IndexError")
    assert fails(lambda: simd.rows_dot(x, 5, 3, y, 1, y)).startswith("IndexError") and fails(lambda: print(simd.max(x, 10))).startswith("ValueError")
    assert simd.dot(x, y) == 10.0 and simd.sum(x, 10) == 0.0
