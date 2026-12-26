# Loops of cgen/fills.rs with conditions on the index around the elements: the first round has to find the element in front of its own, however tight
# the bound of a single place is, and the filled row may be one that is read in another branch.
def branch_start(prev: list[int], row: list[int], n: int) -> str:
    for i in range(n):
        if i < 3:
            row[i + 1] = min(prev[i + 1] + 1, row[i] + 1)
        else:
            row[i + 1] = min(prev[i + 1] + 2, row[i] + 2)
    return str(row)
def branch_start2(prev: list[int], row: list[int], n: int, k: int) -> str:
    for i in range(n):
        if i >= k:
            row[i + 1] = max(prev[i] + 1, row[i] - 1)
        else:
            row[i + 1] = max(row[i] + 3, prev[i + 1])
    return str(row)
def cond_start(prev: list[int], row: list[int], n: int, k: int) -> str:
    for i in range(1, n):
        a = row[i - 1] + 1 if i < k else row[i - 1] - 2
        row[i] = min(prev[i] + 5, a)
    return str(row)
def guard(prev: list[int], row: list[int], n: int) -> str:
    for i in range(n):
        v = prev[i] + 1
        if i > 0:
            v = min(v, row[i - 1] + 1)
        row[i] = v
    return str(row)
def two(prev: list[int], row: list[int], n: int) -> str:
    best, last = 10**9, -5
    for i in range(n):
        best = min(best + 1, prev[i])
        if prev[i] % 3 == 0:
            last = max(last, best)
        row[i] = min(best, last + 4)
    return str((best, last)) + str(row)
def cell(prev: list[int], row: list[int]) -> str:
    seen = 0
    def inner() -> int:
        nonlocal seen
        for i in range(len(prev) - 1):
            if prev[i] > 2:
                seen = prev[i] + 1
            row[i + 1] = min(prev[i] + 1, row[i] + 2, prev[i + 1] + 3)
        return seen
    return str(inner()) + str(seen) + str(row)
def alias(a: list[int], b: list[int], c: list[int]) -> str:
    for i in range(len(a) - 1):
        a[i + 1] = max(b[i] + 1, a[i] + 2, c[i + 1] - 1)
    return str(a) + str(b)
def lcs(a: str, b: str) -> int:
    prev = [0] * (len(a) + 1)
    row = [0] * (len(a) + 1)
    for y in b:
        for i, x in enumerate(a):
            if x == y:
                row[i + 1] = prev[i] + 1
            else:
                row[i + 1] = max(prev[i + 1], row[i])
        prev, row = row, prev
    return prev[len(a)]
def main():
    p = [(k * 37 + 5) % 23 for k in range(24)]
    up, down = [-100 + 50 * k for k in range(24)], [100 - 10 * k for k in range(24)]
    for n in [0, 1, 7, 8, 9, 15, 23]:
        print(branch_start(p, down[:], n), guard(p, up[:], n), two(p, up[:], n))
        for k in [-1, 0, 1, 2, 5, 9, 22, 40]:
            print(n, k, branch_start2(p, down[:], n, k), cond_start(p, up[:], n, k))
    print(cell(p, [4] * 24))
    q = p[:]
    print(alias(q, q, q), alias(q, [0] * 24, q), alias(q, q, [50] * 24), alias(q, [1] * 24, [2] * 24))
    e: list[int] = []
    print(branch_start(e, e, 0), guard(e, e, 0), cond_start(e, e, 0, 0))
    for a in ["the quick brown fox", "the qu\u00efck brown fox", ""]:
        print(lcs(a, "jumps over the lazy dog"), lcs("he quits brown foxes", a))

main()
