# Rows of different lengths (compiler/src/gpu/rows.rs) and loops over all pairs (pair.rs). Everything is also calculated by ordinary code on the processor
import gpu

gpu._all(True)          # also the short loops, for which the processor would be chosen

@gpu
def sparse(start, column, value, x, y):
    parallel for i in range(len(y)):
        s = 0.0
        for k in range(start[i], start[i + 1]): s += value[k] * x[column[k]]
        y[i] = s
@gpu
def pieces(first, end, column, value, x, y):
    parallel for i in range(len(y)):
        s = 0.0
        for k in range(first[i], end[i]): s += value[k] * x[column[k]]
        y[i] = s
@gpu
def more(start, column, value, x, y, a: f32):
    parallel for i in range(len(y)):
        s = y[i]
        for k in range(start[i], start[i + 1]):
            c = column[k]
            s += value[k] * x[c] * a
        y[i] = s + 1
@gpu
def times(start, value, y):
    parallel for i in range(len(y)):
        s = f32(1)
        for k in range(start[i], start[i + 1]): s *= value[k]
        y[i] = s
struct Entry:
    column: u32
    value: f32
@gpu
def entries(start: gpu.Array[u32], e: gpu.Array[Entry], x: gpu.Array[f32], y: gpu.Array[f32]):
    parallel for i in range(len(y)):
        s = f32(0)
        for k in range(start[i], start[i + 1]): s += e[k].value * x[e[k].column]
        y[i] = s

def rows(n: int, kind: int) -> list[int]:
    if kind == 0: return [4 + (i * 7919) % 25 for i in range(n)]
    if kind == 1: return [(i * 31 % 5) * (i % 3) for i in range(n)]                # many empty ones
    if kind == 2: return [9000 if i == n // 2 else i % 4 for i in range(n)]        # one that is longer than several windows
    if kind == 3: return [0 for i in range(n)]
    return [2048 if i % 256 == 255 else 1 if i % 256 == 0 else 0 for i in range(n)]
def starts(lengths: list[int]) -> list[int]:
    out = [0]
    for n in lengths: out.append(out[-1] + n)
    return out

test "rows of all lengths":
    for kind in range(5):
        for n in [1, 2, 255, 256, 257, 700]:
            start = starts(rows(n, kind))
            many = start[-1]
            column = [(k * 7907 + k // 3) % 1000 for k in range(many)]
            value = [f32(k % 9) - 4 for k in range(many)]
            x = [f32(k % 13) - 6 for k in range(1000)]
            want = [f32(0)] * n
            for i in range(n):
                for k in range(start[i], start[i + 1]): want[i] += value[k] * x[column[k]]
            c, v, xs, y = gpu.array(column, u32) if many else gpu.zeros(1, u32), gpu.array(value) if many else gpu.zeros(1), gpu.array(x), gpu.zeros(n)
            s = gpu.array(start, u32)
            sparse(s, c, v, xs, y)
            assert y.tolist() == want, f"kind {kind}, {n} rows"
            # numbers of 64 and of 32 bits with a sign; the bounds in two lists; a sum that goes on from what is there
            sparse(gpu.array(start), gpu.array(column) if many else gpu.zeros(1, int), v, xs, y)
            assert y.tolist() == want, f"int: kind {kind}, {n} rows"
            pieces(gpu.array(start[:-1], i32), gpu.array(start[1:], i32), c, v, xs, y)
            assert y.tolist() == want, f"pieces: kind {kind}, {n} rows"
            more(s, c, v, xs, y, 2)
            assert y.tolist() == [3 * w + 1 for w in want], f"more: kind {kind}, {n} rows"
            if many:
                e = gpu.array([Entry(u32(column[k]), value[k]) for k in range(many)])
                entries(s, e, xs, y)
                assert y.tolist() == want, f"entries: kind {kind}, {n} rows"

test "rows that are too long for a block together":
    start = starts([520] * 300)
    y = gpu.zeros(300)
    sparse(gpu.array(start, u32), gpu.array([k % 50 for k in range(start[-1])], u32), gpu.ones(start[-1]), gpu.array([f32(k % 3) for k in range(50)]), y)
    r = y.tolist()
    for i in range(300): assert r[i] == sum(f32((k % 50) % 3) for k in range(start[i], start[i + 1])), f"{i}"

test "products of rows":
    start = starts([i % 7 for i in range(600)])
    value = [f32(1 + k % 2) for k in range(start[-1])]
    y = gpu.zeros(600)
    times(gpu.array(start, u32), gpu.array(value), y)
    r = y.tolist()
    for i in range(600):
        w = f32(1)
        for k in range(start[i], start[i + 1]): w *= value[k]
        assert r[i] == w

test "rows that do not follow one another":
    # with gaps, in another order, one inside of another one: each thread takes a row, as in every other loop
    n = 600
    x = gpu.array([f32(k % 5) for k in range(50)])
    column = gpu.array([(k * 7) % 50 for k in range(5000)], u32)
    value = gpu.array([f32(k % 3) for k in range(5000)])
    for kind in range(4):
        first = [[8 * i, 8 * (n - 1 - i), i, 100][kind] for i in range(n)]
        end = [first[i] + [5, 8, 40, i % 9][kind] for i in range(n)]
        y = gpu.zeros(n)
        pieces(gpu.array(first, i32), gpu.array(end, i32), column, value, x, y)
        r = y.tolist()
        for i in range(n):
            w = f32(0)
            for k in range(first[i], end[i]): w += f32(k % 3) * f32((k * 7) % 50 % 5)
            assert r[i] == w, f"{kind}: {i}"
    # an end in front of the start is a row without numbers
    y = gpu.full(3, f32(7))
    pieces(gpu.array([5, 9, 5], i32), gpu.array([9, 5, 6], i32), column, value, x, y)
    assert y.tolist()[1] == 0

test "a wrong index in a row":
    start = starts([9] * 700)
    column = [k % 50 for k in range(start[-1])]
    value = gpu.ones(start[-1])
    x = gpu.ones(50)
    for wrong in [0, 2047, 2048, 2303, 6299]:
        c = column.copy()
        c[wrong] = 50 + wrong
        y = gpu.zeros(700)
        said = ""
        try:
            sparse(gpu.array(start, u32), gpu.array(c, u32), value, x, y)
            gpu.sync()
        except IndexError as e: said = f"{e} ({e._detail})"   # the program sees Python's text, the numbers are for the report
        assert said == f"list index out of range (index {50 + wrong}, length 50)", f"{wrong}: {said}"
    # lists that are too short for the last row
    said = ""
    try:
        sparse(gpu.array(start, u32), gpu.array(column, u32), gpu.ones(start[-1] - 1), x, gpu.zeros(700))
        gpu.sync()
    except IndexError as e: said = str(e)
    assert said != ""
    # the next loop is right again
    y = gpu.zeros(700)
    sparse(gpu.array(start, u32), gpu.array(column, u32), value, x, y)
    assert y.tolist() == [f32(9)] * 700

struct Body:
    x: f32
    y: f32
    z: f32
    mass: f32
@gpu
def attract(bodies: gpu.Array[Body], out: gpu.Array[Body], dt: f32):
    parallel for i in range(len(bodies)):
        me = bodies[i]
        x = y = z = f32(0)
        for o in bodies:
            dx, dy, dz = o.x - me.x, o.y - me.y, o.z - me.z
            d = dx * dx + dy * dy + dz * dz + 0.5
            f = o.mass / d
            x += dx * f
            y += dy * f
            z += dz * f
        out[i].x += x * dt
        out[i].y += y * dt
        out[i].z += z * dt
@gpu
def nearest(p: gpu.Array[f32], q: gpu.Array[f32], best: gpu.Array[f32], where: gpu.Array[i32]):
    parallel for i in range(3, len(p)):
        b, w = f32(1e9), -1
        for j in range(len(q)):
            d = abs(q[j] - p[i])
            if d < b: b, w = d, j
        best[i] = b
        where[i] = i32(w)
@gpu
def ranks(p: gpu.Array[i32], rank: gpu.Array[i32], least: int):
    parallel for i in range(len(p)):
        n = 0
        for j in range(len(p)):
            if p[j] < p[i] or (p[j] == p[i] and j < i): n += 1
        if n >= least: rank[i] = i32(n)
@gpu
def dots(p: gpu.Array[f32], q: gpu.Array[f32], out: gpu.Array[f32]):
    parallel for i in range(len(out)):
        s = f32(0)
        for j in range(len(p)): s += p[j] * q[j]
        out[i] = s
@gpu
def wrong_place(p: gpu.Array[f32], many: int, out: gpu.Array[f32]):
    parallel for i in range(len(out)):
        s = f32(0)
        for j in range(many): s += p[j] * f32(i)
        out[i] = s

test "all pairs, even and odd numbers of them":
    for n in [1, 2, 3, 64, 511, 512, 513, 1025]:
        b = [Body(f32(i % 17), f32(i * 5 % 11), f32(i * 3 % 7), f32(1 + i % 4)) for i in range(n)]
        out = gpu.array([Body(f32(i), 1, 2, 3) for i in range(n)])
        attract(gpu.array(b), out, 0.25)
        r = out.tolist()
        for i in range(0, n, 1 if n < 100 else 37):
            x = f32(0)
            for o in b:
                dx, dy, dz = o.x - b[i].x, o.y - b[i].y, o.z - b[i].z
                x += dx * (o.mass / (dx * dx + dy * dy + dz * dz + 0.5))
            assert abs(r[i].x - (f32(i) + x * 0.25)) < 1e-3 * (1 + abs(x)) and r[i].mass == 3, f"{n}: {i}"
        last = r[n - 1]
        assert last.mass == 3 and last.y != 1e9
test "the nearest one and ranks":
    for n in [4, 5, 300, 513, 1030]:
        p = [f32((i * 7919) % 1009) for i in range(n)]
        q = [f32((i * 104729) % 997) + 0.25 for i in range(200)]
        best, where = gpu.full(n, f32(-1)), gpu.full(n, i32(-5))
        nearest(gpu.array(p), gpu.array(q), best, where)
        g, w = best.tolist(), where.tolist()
        assert g[0] == -1 and w[2] == -5
        for i in range(3, n):
            d = [abs(v - p[i]) for v in q]
            assert g[i] == min(d) and int(w[i]) == d.index(min(d)), f"{n}: {i}"
        k = [i32((i * 31) % 97) for i in range(n)]
        rank = gpu.full(n, i32(-1))
        ranks(gpu.array(k), rank, 5)
        order = sorted(range(n), key=lambda i: (int(k[i]), i))
        r = rank.tolist()
        for at, i in enumerate(order): assert int(r[i]) == (at if at >= 5 else -1), f"{n}: {i}"
test "the same sum for every i":
    # it looks like rows of a matrix, but all of them are the same numbers
    for m in [1, 63, 64, 300]:
        for n in [1, 256, 513]:
            y = gpu.zeros(n)
            dots(gpu.array([f32(k % 7) for k in range(m)]), gpu.array([f32(k % 5) for k in range(m)]), y)
            assert y.tolist() == [sum(f32(k % 7) * f32(k % 5) for k in range(m))] * n, f"{m}, {n}"
test "a wrong index in a loop over all pairs":
    said = ""
    try:
        wrong_place(gpu.ones(100), 101, gpu.zeros(513))
        gpu.sync()
    except IndexError as e: said = f"{e} ({e._detail})"   # the program sees Python's text, the numbers are for the report
    assert said == "list index out of range (index 100, length 100)", said
    y = gpu.zeros(513)
    wrong_place(gpu.ones(100), 100, y)
    assert y.tolist() == [f32(100 * i) for i in range(513)]
