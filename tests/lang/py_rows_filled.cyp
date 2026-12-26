# Rows that are made from the row before and from the element that the round before has stored, see cgen/fills.rs: many forms, sizes and
# numbers at the edge of what fits.
import random

def distance(a: str, b: str) -> int:
    if len(a) > len(b): a, b = b, a
    before = list(range(len(a) + 1))
    row = [0] * (len(a) + 1)
    for j, y in enumerate(b):
        row[0] = j + 1
        for i, x in enumerate(a):
            cost = 0 if x == y else 1
            row[i + 1] = min(before[i + 1] + 1, row[i] + 1, before[i] + cost)
        before, row = row, before
    return before[len(a)]

def common(a: list[int], b: list[int]) -> int:
    before = [0] * (len(b) + 1)
    for x in a:
        row = [0] * (len(b) + 1)
        for j in range(len(b)):
            if x == b[j]: row[j + 1] = before[j] + 1
            else: row[j + 1] = max(before[j + 1], row[j])
        before = row
    return before[-1]

def weighted(a: list[int], b: list[int], gap: int, start: list[int]) -> list[int]:
    before = start[:]
    row = [0] * (len(b) + 1)
    for k in range(len(a)):
        row[0] = before[0] - gap
        for j in range(len(b)):
            row[j + 1] = max(before[j] + (2 if a[k] == b[j] else -1), max(row[j] - gap, before[j + 1] - gap))
        before, row = row, before
    return before

def table(a: str, b: str) -> list[list[int]]:
    t = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a) + 1): t[i][0] = i
    for j in range(len(b) + 1): t[0][j] = j
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            t[i][j] = min(t[i - 1][j] + 1, t[i][j - 1] + 1, t[i - 1][j - 1] + (a[i - 1] != b[j - 1]))
    return t

def path(grid: list[list[int]]) -> list[int]:
    best = [10**18] * (len(grid[0]) + 1)
    best[0] = 0
    for cells in grid:
        for j in range(len(cells)):
            best[j + 1] = min(best[j + 1], best[j]) + cells[j]
        best[0] = 10**18
    return best

def kept(xs: list[int], n: int) -> list[int]:
    out = [0] * (n + 1)
    left = 7
    other = 0
    for i in range(n):
        if xs[i] > 3: other = left
        left = min(left + 1, xs[i] + other)
        out[i + 1] = left
    out.append(left)
    out.append(other)
    return out

def itself(row: list[int], before: list[int]) -> list[int]:
    # both may be the same list
    for i in range(len(row) - 1):
        row[i + 1] = min(before[i + 1] + 1, row[i] + 1, before[i] + 5)
    return row

def edge(before: list[int], row: list[int], more: int) -> str:
    try:
        for i in range(len(before) - 1):
            row[i + 1] = max(before[i + 1] + 1, row[i] + more)
        return "ok " + str(row)
    except OverflowError:
        return "overflow " + str(row)
    except IndexError:
        return "index " + str(row)

def words(r: random.Random, n: int, letters: str) -> str:
    return "".join([letters[r.randrange(len(letters))] for _ in range(n)])

def main():
    r = random.Random(5)
    for n in list(range(12)) + [31, 64, 65]:
        for m in [0, 1, 2, 5, 17, 40]:
            for letters in ["ab", "abcdefgh", "a\u00e9\u4e2d\U0001f600"]:
                a, b = words(r, n, letters), words(r, m, letters)
                t = table(a, b)
                d = distance(a, b)
                assert d == t[len(a)][len(b)]
                xs, ys = [r.randrange(4) for _ in range(n)], [r.randrange(4) for _ in range(m)]
                w = weighted(xs, ys, 2, [-j for j in range(m + 1)])
                print(n, m, d, common(xs, ys), w[-1], sum(w), end=";")
        print()
    for n in [1, 2, 9, 30]:
        grid = [[r.randrange(-50, 1000) for _ in range(n)] for _ in range(7)]
        print(path(grid))
        print(kept([r.randrange(-9, 9) for _ in range(n)], n))
        xs = [r.randrange(100) for _ in range(n)]
        print(itself(xs[:], [r.randrange(100) for _ in range(n)]))
        print(itself(xs, xs))
    grid = [[2**33 + j, 2**40, -2**45, 3] for j in range(5)]
    print(path(grid))
    print(edge([0] * 5, [0] * 5, 3))
    print(edge([0] * 5, [2**60, 0, 0, 0, 0], 2**60))
    print(edge([-2**62] * 5, [-2**62 - 2**62, 0, 0, 0, 0], 1))
    print(edge([2**61 - 1] * 4, [2**61 - 1] * 4, 1))
    print(edge([1, 2, 3, 4], [5, 6, 7], 1))
    print(edge([1, 2, 3, 4], [5], 1))
    print(edge([], [], 1))

main()
