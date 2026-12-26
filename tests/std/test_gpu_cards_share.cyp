# Blocks that share lists on every card, a wrong index inside of one, and running sums (the second half of test_gpu_cards.cyp, so that neither takes long)
import gpu
gpu._all(True)

@gpu
def shares(a: gpu.Array[f32], low: gpu.Array[f32], r: gpu.Array[f32], many: gpu.Array[i32]):
    parallel for g in range(len(low)):
        part, count = [f32(0)] * 700, [i32(0)] * 16
        parallel for i in range(700): part[i] = a[g * 700 + i] * 2.0
        least, most, s = f32(1e30), f32(-1e30), f32(0)
        parallel for i in range(700):
            least = min(least, part[i])
            most = max(most, part[i])
            s += part[i]
            count[i % 16] += i32(1) if part[i] > 0.0 else i32(0)
        low[g] = least + most
        n = i32(0)
        for k in range(16): n += count[k]
        many[g] = n
        parallel for i in range(700): r[g * 700 + i] = part[699 - i] + (part[i - 1] if i > 0 else f32(0)) + least
        if n > 350:
            parallel for i in range(300): r[g * 700 + i] = r[g * 700 + i] + s * 0.0
test "blocks that share lists, sums and counters":
    n = 9
    xs = [f32((i * 7919 % 1001) - 500) / 8 for i in range(n * 700)]
    a, low, r, many = gpu.array(xs), gpu.zeros(n), gpu.zeros(n * 700), gpu.zeros(n, i32)
    shares(a, low, r, many)
    got, lows, counts = r.tolist(), low.tolist(), many.tolist()
    for g in range(n):
        part = [x * 2 for x in xs[g * 700:g * 700 + 700]]
        assert float(lows[g]) == float(min(part)) + float(max(part))
        assert int(counts[g]) == len([x for x in part if x > 0])
        for i in range(700): assert float(got[g * 700 + i]) == float(part[699 - i]) + (float(part[i - 1]) if i > 0 else 0.0) + float(min(part))

@gpu
def wrong(a: gpu.Array[f32], r: gpu.Array[f32], far: int):
    parallel for g in range(len(r)):
        part = [f32(0)] * 512
        parallel for i in range(512): part[i] = a[g * 512 + i + far]
        s = f32(0)
        parallel for i in range(512): s += part[i]
        r[g] = s
test "a wrong index inside of a block is told, and the block comes to its end":
    a, r = gpu.full(4096, f32(1)), gpu.zeros(8)
    wrong(a, r, 0)
    assert r.tolist() == [f32(512)] * 8
    said = ""
    try:
        wrong(a, r, 1)
        gpu.sync()
    except IndexError as e: said = f"{e} ({e._detail})"   # the program sees Python's text, the numbers are for the report
    assert "4096" in said, said
    wrong(a, r, 0)
    assert r.tolist() == [f32(512)] * 8

test "running sums of fractions":
    for n in [100, 4096, 70000]:
        xs = [f32(gpu.Random(5, i).random()) for i in range(n)]
        r = gpu.cumsum(gpu.array(xs)).tolist()
        s = 0.0
        for i in range(n):
            s += float(xs[i])
            assert abs(float(r[i]) - s) <= 1e-5 * s + 1e-6, f"{n}: {i}: {r[i]} {s}"
