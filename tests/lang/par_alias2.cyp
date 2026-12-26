# A list that is written in a parallel loop and also part of an object that the loop reads: the result is that of an ordinary loop.
class Holder:
    rows: list[list[int]]
    next: Holder?
struct Pair:
    a: list[int]
    b: int
def through_object(row: list[int], h: Holder, n: int) -> int:
    total = 0
    parallel for i in range(n):
        row[i] = i
        total += h.rows[0][(i * 7919) % n]
    return total
def through_list(row: list[int], grid: list[list[int]], n: int) -> int:
    total = 0
    parallel for i in range(n):
        row[i] = i
        total += grid[0][(i * 7919) % n]
    return total
def through_tuple(row: list[int], p: Pair, q: (int, list[int]), n: int) -> int:
    total = 0
    parallel for i in range(n):
        row[i] = i
        total += p.a[(i * 7919) % n] + q[1][(i * 31) % n]
    return total
def through_dict(row: list[int], d: dict[str, list[list[int]]], n: int) -> int:
    total = 0
    parallel for i in range(n):
        row[i] = i
        total += d["x"][0][(i * 7919) % n]
    return total
def plain(n: int, k: int, m: int) -> int:
    row = [0] * n
    total = 0
    for i in range(n):
        row[i] = i
        total += row[(i * k) % n]
        if m: total += row[(i * m) % n]
    return total
def main():
    n = 200000
    h = Holder([[5], [0] * n], None)
    h.rows[0] = h.rows[1]
    h.next = h
    want = plain(n, 7919, 0)
    for k in range(5):
        for r in h.rows:
            for i in range(n): r[i] = 0
        assert through_object(h.rows[0], h, n) == want
        grid = [[0] * n, [1] * n]
        assert through_list(grid[0], grid, n) == want
        row = [0] * n
        assert through_dict(row, {"x": [row]}, n) == want
        row = [0] * n
        assert through_tuple(row, Pair(row, 3), (1, row), n) == plain(n, 7919, 31)
    # not shared: still in parallel, and right
    a = [[float(i + j) for j in range(300)] for i in range(300)]
    out = [0.0] * 300
    x = [1.0] * 300
    parallel for i in range(300):
        s = 0.0
        for j in range(300): s += a[i][j] * x[j]
        out[i] = s
    print(sum(out), "ok")
main()
