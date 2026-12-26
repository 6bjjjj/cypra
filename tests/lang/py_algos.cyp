# Graphs, heaps, dynamic programming, simulation
def dijkstra(graph, start):
    dist = {start: 0}
    done = set()
    while True:
        best = None
        bd = 0
        for n, d in dist.items():
            if n not in done and (best is None or d < bd):
                best = n
                bd = d
        if best is None: break
        done.add(best)
        for m, w in graph[best]:
            nd = bd + w
            if m not in dist or nd < dist[m]:
                dist[m] = nd
    return dist
g = {"a": [("b", 7), ("c", 3)], "b": [("d", 2)], "c": [("b", 1), ("d", 8)], "d": []}
g["d"].append(("a", 1))
print(sorted(dijkstra(g, "a").items()))
def push(h, x):
    h.append(x)
    i = len(h) - 1
    while i > 0:
        p = (i - 1) // 2
        if h[p] <= h[i]: break
        h[p], h[i] = h[i], h[p]
        i = p
def pop(h):
    top = h[0]
    last = h.pop()
    if h:
        h[0] = last
        i = 0
        while True:
            c = 2 * i + 1
            if c >= len(h): break
            if c + 1 < len(h) and h[c + 1] < h[c]: c += 1
            if h[i] <= h[c]: break
            h[i], h[c] = h[c], h[i]
            i = c
    return top
h = []
for x in [5, 2, 8, 1, 9, 3]: push(h, x)
print([pop(h) for _ in range(6)])
h2 = []
for w in ["pear", "fig", "apple"]: push(h2, (len(w), w))
print(pop(h2), pop(h2))
def lcs(a, b):
    dp = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            dp[i][j] = dp[i - 1][j - 1] + 1 if a[i - 1] == b[j - 1] else max(dp[i - 1][j], dp[i][j - 1])
    out = []
    i, j = len(a), len(b)
    while i > 0 and j > 0:
        if a[i - 1] == b[j - 1]:
            out.append(a[i - 1])
            i -= 1
            j -= 1
        elif dp[i - 1][j] >= dp[i][j - 1]: i -= 1
        else: j -= 1
    return "".join(reversed(out))
print(lcs("AGGTABQRS", "GXTXAYBRS"))
def knap(items, cap):
    best = [0] * (cap + 1)
    for w, v in items:
        for c in range(cap, w - 1, -1):
            best[c] = max(best[c], best[c - w] + v)
    return best[cap]
print(knap([(1, 1), (3, 4), (4, 5), (5, 7)], 7))
def life(cells, steps):
    for _ in range(steps):
        counts = {}
        for (x, y) in cells:
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    if dx or dy:
                        k = (x + dx, y + dy)
                        counts[k] = counts.get(k, 0) + 1
        cells = {c for c, n in counts.items() if n == 3 or (n == 2 and c in cells)}
    return cells
print(sorted(life({(1, 0), (2, 1), (0, 2), (1, 2), (2, 2)}, 4)))
def solve(n):
    cols, d1, d2 = set(), set(), set()
    count = 0
    def place(r):
        nonlocal count
        if r == n:
            count += 1
            return
        for c in range(n):
            if c in cols or r + c in d1 or r - c in d2: continue
            cols.add(c); d1.add(r + c); d2.add(r - c)
            place(r + 1)
            cols.remove(c); d1.remove(r + c); d2.remove(r - c)
    place(0)
    return count
print([solve(n) for n in range(1, 8)])
def collatz(n):
    steps = 0
    while n != 1:
        n = n // 2 if n % 2 == 0 else 3 * n + 1
        steps += 1
    return steps
print(max(range(1, 1000), key=collatz), collatz(871))
def primes():
    found = []
    n = 2
    while True:
        if all(n % p for p in found if p * p <= n):
            found.append(n)
            yield n
        n += 1
out = []
for p in primes():
    if p > 40: break
    out.append(p)
print(out)
text = "it was the best of times it was the worst of times"
index = {}
for i, w in enumerate(text.split()):
    if w not in index: index[w] = []
    index[w].append(i)
print({k: v for k, v in index.items() if len(v) > 1})
print([(a, b, c) for a in range(1, 20) for b in range(a, 20) for c in range(b, 20) if a * a + b * b == c * c])
def bin_search(xs, t):
    lo, hi = 0, len(xs)
    while lo < hi:
        mid = (lo + hi) // 2
        if xs[mid] < t: lo = mid + 1
        else: hi = mid
    return lo if lo < len(xs) and xs[lo] == t else -1
print(bin_search([1, 3, 5, 7, 9], 7), bin_search([1, 3, 5], 4))
rows = [["name", "qty"], ["bolt", "12"], ["nut", "7"]]
widths = [max(len(r[i]) for r in rows) for i in range(2)]
for r in rows:
    print(" | ".join(c.ljust(w) for c, w in zip(r, widths)))
matrix = [[1, 2, 3], [4, 5, 6]]
print([[row[i] for row in matrix] for i in range(3)], [x for row in matrix for x in row])
s = "The quick brown fox"
print("".join(c for c in s if c.lower() in "aeiou"), " ".join(w[::-1] for w in s.split()), {c: s.count(c) for c in "aeiou" if c in s})
caesar = "".join(chr((ord(c) - 97 + 3) % 26 + 97) if c.islower() else c for c in s)
print(caesar)
