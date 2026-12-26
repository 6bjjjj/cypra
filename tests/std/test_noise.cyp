import noise, math

def close(a, b, e: float = 1e-6) -> bool: return abs(float(a) - float(b)) <= e
def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def in_thread(seed: int) -> float: return noise.Generator(seed).snoise2(0.5, 0.7) + noise.pnoise2(0.5, 0.7)

test "known numbers":
    # Ken Perlin's reference program gives 0.13691995878400012 for this place
    assert close(noise.pnoise3(3.14, 42, 7), 0.13691995878400012, 1e-5)
    assert noise.pnoise2(3, -5) == 0 and noise.pnoise3(1, 2, 3) == 0 and noise.pnoise1(7) == 0 and noise.snoise2(0, 0) == 0 and noise.snoise3(0, 0, 0) == 0

test "range, smoothness, slopes":
    lo, hi, total = 0.0, 0.0, 0.0
    for i in range(4000):
        x, y, z = i * 0.137, i * 0.731, i * 0.377
        for v in [noise.snoise2(x, y), noise.snoise3(x, y, z), noise.snoise4(x, y, z, x + y), noise.pnoise1(x), noise.pnoise2(x, y), noise.pnoise3(x, y, z)]:
            lo, hi, total = min(lo, v), max(hi, v), total + v
        assert abs(noise.snoise2(x, y) - noise.snoise2(x + 1e-3, y)) < 0.01 and abs(noise.pnoise3(x, y, z) - noise.pnoise3(x, y, z + 1e-3)) < 0.01
        assert abs(noise.snoise3(x, y, z) - noise.snoise3(x, y + 1e-3, z)) < 0.01 and abs(noise.snoise4(x, y, z, 1) - noise.snoise4(x, y, z, 1.001)) < 0.01
    assert -1.01 < lo < -0.7 and 0.7 < hi < 1.01 and abs(total / 24000) < 0.02

test "octaves and repetition":
    a, b, c = noise.pnoise2(0.3, 0.4), noise.pnoise2(0.6, 0.8), noise.pnoise2(1.2, 1.6)
    assert close(noise.pnoise2(0.3, 0.4, octaves=3), (a + b * 0.5 + c * 0.25) / 1.75) and close(noise.pnoise2(0.3, 0.4, 2, 0.25, 4.0), (a + c * 0.25) / 1.25)
    for x in [0.3, 2.7, -1.6]:
        assert close(noise.pnoise2(x, 0.4, repeatx=5, repeaty=7), noise.pnoise2(x + 5, 7.4, repeatx=5, repeaty=7)) and close(noise.pnoise1(x, repeat=6), noise.pnoise1(x + 6, repeat=6))
        assert close(noise.pnoise3(x, 0.4, 0.5, 2, repeatz=3), noise.pnoise3(x, 0.4, 3.5, 2, repeatz=3), 1e-5) and close(noise.snoise2(x, 0.3, 2, repeatx=8), noise.snoise2(x + 8, 0.3, 2, repeatx=8), 1e-4)
        assert close(noise.snoise2(x, 0.3, repeatx=8, repeaty=9), noise.snoise2(x + 8, 9.3, repeatx=8, repeaty=9), 1e-4)
    assert noise.pnoise2(0.3, 0.4, base=7) != a and noise.snoise2(0.3, 0.4, base=2.0) == noise.snoise2(2.3, 2.4)

test "grids and points are the single numbers":
    xs, ys, zs = noise.positions(-20.0, 0.173, 19), noise.positions(-300.0, 7.31, 41), noise.positions(5.0, 0.31, 7)
    for n in [1, 3]:
        a, b = noise.snoise2_grid(xs, ys, n, base=1.5), noise.pnoise2_grid(xs, ys, n, repeatx=10, repeaty=77, base=300)
        c, d = noise.snoise3_grid(xs, ys, zs, n, 0.4, 1.9), noise.pnoise3_grid(xs, ys, zs, n, repeatz=2)
        for i in range(19):
            for j in range(41):
                assert float(a[i * 41 + j]) == noise.snoise2(xs[i], ys[j], n, base=1.5) and float(b[i * 41 + j]) == noise.pnoise2(xs[i], ys[j], n, repeatx=10, repeaty=77, base=300)
                for k in range(7):
                    assert float(c[(i * 41 + j) * 7 + k]) == noise.snoise3(xs[i], ys[j], zs[k], n, 0.4, 1.9) and float(d[(i * 41 + j) * 7 + k]) == noise.pnoise3(xs[i], ys[j], zs[k], n, repeatz=2)
        p, q = noise.snoise2_points(ys, ys[::-1], n), noise.pnoise2_points(ys, ys[::-1], n)
        r, s = noise.snoise3_points(ys, ys[::-1], ys, n), noise.pnoise3_points(ys, ys[::-1], ys, n)
        for i in range(41):
            assert float(p[i]) == noise.snoise2(ys[i], ys[40 - i], n) and float(q[i]) == noise.pnoise2(ys[i], ys[40 - i], n)
            assert float(r[i]) == noise.snoise3(ys[i], ys[40 - i], ys[i], n) and float(s[i]) == noise.pnoise3(ys[i], ys[40 - i], ys[i], n)

test "into a list, on all cores":
    xs = noise.positions(0.0, 0.01, 400)
    big = noise.snoise2_grid(xs, xs)
    out = [f32(9)] * 160010
    assert noise.snoise2_grid(xs, xs, out=out, at=5) is out and out[4] == 9 and out[160005] == 9 and out[5:160005] == big and float(big[400 * 399 + 7]) == noise.snoise2(xs[399], xs[7])
    rows = parallel [noise.snoise2_grid([x], xs) for x in xs]
    assert rows[123] == big[123 * 400:124 * 400] and noise.snoise2_grid([], xs) == []

test "seeds":
    a, b, c = noise.Generator(1), noise.Generator(1), noise.Generator(2)
    assert a.snoise2(0.3, 0.4) == b.snoise2(0.3, 0.4) != c.snoise2(0.3, 0.4) and noise.Generator().pnoise3(0.1, 0.2, 0.3) == noise.pnoise3(0.1, 0.2, 0.3)
    xs = noise.positions(0.0, 0.1, 20)
    assert float(c.pnoise2_grid(xs, xs)[21]) == c.pnoise2(xs[1], xs[1]) and (spawn in_thread(7)).join() == in_thread(7)

test "wrong use":
    xs = [f32(1), f32(2)]
    assert fails(lambda: noise.snoise2(1, 2, octaves=0)) == "ValueError('Expected octaves value > 0')" and fails(lambda: noise.pnoise2_grid(xs, xs, -1))[:10] == "ValueError"
    assert fails(lambda: noise.snoise2_points(xs, [f32(1)]))[:10] == "ValueError" and fails(lambda: noise.snoise2_grid(xs, xs, out=[f32(0)] * 3)) == "IndexError('4 numbers from place 0 on do not fit into a list of 3')"
    assert fails(lambda: noise.snoise3_grid(xs, xs, xs, out=[f32(0)] * 9, at=-1))[:10] == "IndexError" and fails(lambda: noise.snoise2(math.nan, 0)) != "no exception"
    assert len(noise.snoise2_grid([f32(math.nan), f32(1e30), f32(math.inf)], xs, 9)) == 6
