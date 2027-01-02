# one note for one loop, also when it stands in a generic function, in `finally`, or runs in several tasks; none when the loop would stay on one core anyway
def fill[T](row: list[int], grid: list[list[int]], x: T) -> str:
    parallel for i in range(4): row[i] = grid[0][3 - i] + 1
    return str(x)
def last(row: list[int], grid: list[list[int]], bad: bool):
    try:
        if bad: raise ValueError("x")
    finally:
        parallel for i in range(4): row[i] = grid[0][3 - i] + 1
def one(row: list[int], grid: list[list[int]], n: int):
    parallel for i in range(n): row[i] = grid[0][0] + 1
def inner(k: int) -> int:
    g = [[k, 1, 2, 3]]
    return deep(g[0], g)
def deep(row: list[int], grid: list[list[int]]) -> int:
    parallel for i in range(4): row[i] = grid[0][3 - i] + 1
    return sum(row)
def task(k: int) -> int:
    g = [[k, 1, 2, 3]]
    print_nothing = shared(g[0], g)
    return print_nothing
def shared(row: list[int], grid: list[list[int]]) -> int:
    parallel for i in range(4): row[i] = grid[0][3 - i] + 1
    return sum(row)
g = [[1, 2, 3, 4], [5]]
print(fill(g[0], g, 1), fill(g[0], g, "a"), fill(g[0], g, 2.5), g[0])
last(g[0], g, False)
try: last(g[0], g, True)
except ValueError: print(g[0])
one(g[0], g, 1)
out = [0] * 6
parallel for k in range(6): out[k] = inner(k)
print(out)
ts = [spawn task(k) for k in range(4)]
print([t.join() for t in ts])
ys = parallel [len(g[k % 2]) for k in range(5)]
print(ys)
def through(w: list[list[int]], out: list[int]):
    parallel for i, r in enumerate(w): out[i] = r[0]
w = [[7, 8], [9]]
through(w, w[0])
print(w)
