# Short lists on the stack: made again in loops, from their own old elements, walked over while they are replaced, passed to functions.
def total(xs: list[int]) -> int:
    t = 0
    for i in range(len(xs)): t += xs[i] * (i + 1)
    return t
def bump(xs: list[int], k: int) -> None:
    for i in range(len(xs)): xs[i] += k
def scratch(n: int) -> int:
    out = 0
    for k in range(n):
        a = [k] * 6
        b = [k, k + 1, k + 2]
        bump(a, k)
        a[k % 6] = 100
        out += total(a) - total(b)
    return out
print(scratch(20))
def turning() -> list[int]:
    x = [1, 2, 3]
    seen = []
    for _ in range(4):
        x = [x[1], x[2], x[0]]
        seen.append(x[0] * 100 + x[1] * 10 + x[2])
    return seen
print(turning())
def replaced_while_walking() -> int:
    x = [1, 2, 3, 4]
    s = 0
    for v in x:
        s = s * 10 + v
        x = [9, 9, 9, 9]
    return s + x[0]
print(replaced_while_walking())
def two_names() -> int:
    x = [1, 2, 3]
    y = x
    x = [4, 5, 6]
    x[0] = 7
    return y[0] * 10 + x[0]
print(two_names())
def loop_with_old(n: int) -> int:
    last = [0, 0]
    r = 0
    for i in range(n):
        now = [i, i * i]
        r += last[1] + now[0]
        last = now
    return r
print(loop_with_old(6))
def leaves() -> list[int]:
    x = [1, 2, 3]
    x[1] = 5
    return x
p, q = leaves(), leaves()
p[0] = 9
print(p, q)
def kept(store: list[list[int]]) -> None:
    for i in range(3):
        row = [i, i + 1]
        store.append(row)
rows: list[list[int]] = []
kept(rows)
print(rows)
def deep(n: int) -> int:
    x = [n, n + 1, n + 2]
    if n > 0: x[1] += deep(n - 1)
    return x[0] + x[1] + x[2]
print(deep(10))
def words(n: int) -> str:
    w = ["x", "y", "z" * n]
    w[0] = w[0] + str(n)
    return "-".join(w)
print(words(2), words(3))
def rows_of(n: int) -> int:
    grid = [[0] * 3, [1] * 3, [n] * 3]
    grid[0][1] = 5
    grid[1] = grid[2]
    grid[1][0] += 1
    return grid[2][0] * 100 + grid[0][1] * 10 + len(grid)
print(rows_of(4))
def branch(c: bool) -> int:
    if c: x = [1, 2, 3]
    else: x = [4, 5]
    return x[-1] + len(x)
print(branch(True), branch(False))
def caught() -> int:
    x = [1, 2, 3]
    try:
        x = [4, 5, 6]
        x[0] = x[7]
    except IndexError:
        x[2] += 1
    finally:
        y = [x[0], x[2]]
    return y[0] * 10 + y[1]
print(caught())
def counted(n: int) -> int:
    dirs = [d * 2 for d in [1, 2, 3]]
    r = 0
    for i in range(n):
        for d in dirs: r = (r * 7 + d + i) % 1000003
    return r + len(dirs)
print(counted(50))

SIZE = 8
TABLE = [i * i for i in range(SIZE)]
FIXED = [3, 1, 2]
GROWING = [1, 2]
def look(i: int) -> int: return TABLE[i % SIZE] + FIXED[i % 3]
GROWING.append(3)
FIXED[0] = 30
print(sum(look(i) for i in range(20)), len(GROWING), GROWING, FIXED, len(TABLE))
def main():
    counts = [0] * 300
    x = 7
    for i in range(1000):
        x = x * 48271 % 2147483647
        counts[x % 300] += 1
    big = [0.0] * 500
    for i in range(500): big[i] = i / 7
    print(sum(counts), max(counts), counts[:5], round(sum(big), 6), big[-1] == big[499])
main()
for k in [3, 1, 2]:
    for name in ["one", "two"]:
        for u, v in [(1, 0.5), (2, 1.5)]: print(k, name, u + v, end=" ")
print()
def sides():
    r = []
    for side in [8, 16]:
        for i in range(3):
            if i == side // 8: continue
            if side == 16 and i == 1: break
            r.append(side + i)
    for side in range(8, 17, 8):
        k = 0
        while True:
            k += side
            if side == 8 and k > 20: break
            if k > 40: break
        r.append(k)
    return r
print(sides())
