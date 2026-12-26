# Loops for which the compiler fetches memory ahead of time (compiler/src/cgen/ahead.rs): the lists and tables are large enough for it, and the
# loops change what they walk, end early, meet missing things and wrong numbers. Nothing of that may differ from Python.
import heapq
from collections import deque, Counter, defaultdict, OrderedDict
from dataclasses import dataclass

N = 90000

def numbers(n: int, seed: int) -> list[int]:
    out: list[int] = []
    r = seed
    for _ in range(n):
        r = (r * 1103515245 + 12345) % 2147483648
        out.append((r >> 8) % n)
    return out

class Node:
    def __init__(self, value: int):
        self.value = value
        self.next: Node | None = None
        self.kids: list[Node] = []
    def weight(self) -> int: return self.value % 100
class Heavy(Node):
    def __init__(self, value: int, extra: int):
        super().__init__(value)
        self.extra = extra
        self.friend: Heavy | None = None
    def weight(self) -> int: return self.extra + (self.friend.extra if self.friend is not None else 0)

def attempt(f, *args) -> str:
    try: return str(f(*args))
    except (IndexError, KeyError, ZeroDivisionError, RuntimeError) as e: return type(e).__name__

# ---------------------------------------------------------------- lists

def through(order: list[int], data: list[int]) -> int:
    total = 0
    for i in order: total += data[i]
    for k in range(len(order) - 1, -1, -3): total += data[order[k]] * 2
    for k, i in enumerate(order): total += data[data[i] % len(data)] % (k + 1)
    return total

# one of the numbers is no index
def broken(order: list[int], data: list[int], at: int, bad: int) -> tuple[int, int]:
    old = order[at]
    order[at] = bad
    total = seen = 0
    try:
        for i in order:
            total += data[i]
            seen += 1
    except IndexError: total = -total
    order[at] = old
    return (seen, total)

def shrinking(xs: list[int], data: list[int]) -> tuple[int, int]:
    total = rounds = 0
    for x in xs:
        rounds += 1
        total += data[x]
        if x % 5 == 0: xs.pop()
        if rounds == 40000: del xs[50000:]
        if rounds == 45000: data = data[:]
    return (rounds, total)

def cleared(xs: list[int], data: list[int]) -> tuple[int, int]:
    total = rounds = 0
    try:
        for x in xs:
            rounds += 1
            total += data[x]
            if rounds == 30000: data.clear()
    except IndexError: total += 1
    for x in xs:
        rounds += 1
        if rounds == 60000: xs.clear()
    return (rounds, total)

def pairs(a: list[int], short: list[Node], b: list[int]) -> int:
    total = 0
    for x, n, y in zip(a, short, b): total += b[x] + n.value + a[y]
    for (k, n), x in zip(enumerate(short, 5), a): total += b[x] * k % 7 + n.weight()
    return total

def rows(adj: list[list[int]], rank: list[float]) -> float:
    new = [0.0] * len(adj)
    for u in range(len(adj)):
        s = 0.0
        for v in adj[u]: s += rank[v] / (len(adj[v]) + 1)
        new[u] = s
    return sum(new)

def flat(start: list[int], ends: list[int], x: list[int]) -> int:
    total = 0
    for u in range(len(start) - 1):
        for k in range(start[u], start[u + 1]): total += x[ends[k]] * (u & 3)
    return total

# ---------------------------------------------------------------- tables

def counting(xs: list[int]) -> str:
    counts: dict[int, int] = {}
    for x in xs: counts[x] = counts.get(x, 0) + 1
    names: dict[str, int] = {}
    for x in xs: names[str(x % 40000)] = names.get(str(x % 40000), 0) + 1
    words = [str(x % 30000) for x in xs]
    held = Counter(words)
    twice = [x for x in xs if counts[x] == 2]
    both: dict[tuple[int, int], int] = {}
    for x, y in zip(xs, twice): both[(x, y % 3)] = both.get((x, y % 3), 0) + y
    groups = defaultdict(list)
    for x in xs: groups[x % 20011].append(x)
    seen: set[int] = set()
    double = 0
    for x in xs:
        if x in seen: double += 1
        else: seen.add(x)
    left = set(range(0, N, 2))
    for x in xs: left.discard(x)
    return f"{len(counts)} {len(names)} {held.most_common(1)[0][1]} {len(twice)} {len(both)} {sum(both.values())} {len(groups)} {double} {len(left)} {any(x in left for x in xs)}"

def changing(xs: list[int]) -> tuple[int, int, int]:
    table = {i: i * 3 for i in range(N)}
    total = missing = 0
    for k, x in enumerate(xs):
        v = table.get(x)
        if v is None: missing += 1
        else: total += v
        if k % 3 == 0: table.pop(x, None)
        if k == 60000: table.clear()
        if k == 60010: table = {i: 1 for i in range(0, N, 3)}
        if k == 75000: table[x] = 7
    return (total, missing, len(table))

def absent(xs: list[int]) -> int:
    table = {i: str(i) for i in range(N)}
    del table[xs[70000]]
    total = 0
    for x in xs: total += len(table[x])
    return total

def joined(orders: list[int], people: dict[int, Node]) -> int:
    total = 0
    for o in orders:
        p = people.get(o)
        if p is None: continue
        total += p.value
        if p.next is not None: total += p.next.value
    for k in people:                         # in the order of the table, which has holes
        n = people[k]
        if n.next is None: total += k
    for k, n in people.items():
        for c in n.kids: total += c.value
    for n in people.values(): total += n.weight()
    return total

# ---------------------------------------------------------------- queues

def search(adj: list[list[int]], s: int) -> int:
    dist = [-1] * len(adj)
    dist[s] = 0
    queue = [s]
    total = 0
    for u in queue:
        d = dist[u]
        total += d
        for v in adj[u]:
            if dist[v] < 0:
                dist[v] = d + 1
                queue.append(v)
    return total

def search_deque(adj: dict[int, list[int]], s: int) -> int:
    dist = {s: 0}
    q = deque([(s, 0)])
    while q:
        u, d = q.popleft()
        for v in adj[u]:
            if v not in dist:
                dist[v] = d + 1
                q.append((v, d + 1))
    return sum(dist.values())

def by_levels(adj: list[list[int]], s: int) -> tuple[int, int]:
    seen = [False] * len(adj)
    seen[s] = True
    q = deque([s])
    level = total = 0
    while q:
        for _ in range(len(q)):
            u = q.popleft()
            total += level
            for v in adj[u]:
                if not seen[v]:
                    seen[v] = True
                    q.append(v)
        level += 1
    return (level, total)

def paths(adj: list[list[int]], cost: list[int], s: int) -> int:
    dist = [1 << 60] * len(adj)
    dist[s] = 0
    heap = [(0, s)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist[u]: continue
        for v in adj[u]:
            nd = d + cost[v] % 50 + 1
            if nd < dist[v]:
                dist[v] = nd
                heapq.heappush(heap, (nd, v))
    return sum(d for d in dist if d < 1 << 60)

def stack(adj: list[list[int]]) -> int:
    seen = [False] * len(adj)
    parts = 0
    for s in range(len(adj)):
        if seen[s]: continue
        parts += 1
        todo = [s]
        while todo:
            u = todo.pop()
            if seen[u]: continue
            seen[u] = True
            for v in adj[u]:
                if not seen[v]: todo.append(v)
    return parts

def head_and_tail(order: list[int], data: list[int]) -> int:
    queue = [0] * len(order)
    queue[0] = order[0]
    head, tail, total = 0, 1, 0
    while head < tail:
        u = queue[head]
        head += 1
        total += data[u]
        if tail < len(queue):
            queue[tail] = order[data[u] % len(order)]
            tail += 1
    return total

# trees that lie in lists
def down(h: list[int], i: int, n: int):
    while True:
        k = 2 * i + 1
        if k >= n: break
        if k + 1 < n and h[k + 1] < h[k]: k += 1
        if h[i] <= h[k]: break
        h[i], h[k] = h[k], h[i]
        i = k

def heaps(xs: list[int]) -> tuple[int, int, int]:
    h = xs + xs
    n = len(h)
    for i in range(n // 2 - 1, -1, -1): down(h, i, n)
    total = 0
    for k in range(5000):
        total += h[0] * k
        n -= 1
        h[0], h[n] = h[n], h[0]
        down(h, 0, n)
    q = [(x % 1000, i) for i, x in enumerate(xs)]
    heapq.heapify(q)
    last = 0
    for k in range(20000):
        x, i = heapq.heappop(q)
        last = (last * 7 + i) % 1000003
        if k % 3: heapq.heappush(q, (x + i % 50, k))
    deep, i = 0, 0
    while i < len(h):
        deep += h[i]
        i = 2 * i + (1 if h[i] % 3 else 2)
    return (total, last, deep)

# ---------------------------------------------------------------- searches in tables, and functions

def find(parent: list[int], x: int) -> int:
    while parent[x] != x:
        parent[x] = parent[parent[x]]
        x = parent[x]
    return x

def union(a: list[int], b: list[int]) -> tuple[int, int]:
    parent = list(range(N))
    parts = N
    for x, y in zip(a, b):
        u, v = find(parent, x), find(parent, y)
        if u != v:
            parent[u] = v
            parts -= 1
    up = list(range(N))
    def top(x: int) -> int:
        while up[x] != x: x = up[x]
        return x
    for x, y in zip(a, b):
        u, v = top(x), top(y)
        if u != v: up[max(u, v)] = min(u, v)
    return (parts, len({top(x) for x in a[:1000]}))

def addressing(xs: list[int]) -> tuple[int, int]:
    mask = (1 << 18) - 1
    keys = [-1] * (mask + 1)
    counts = [0] * (mask + 1)
    steps = 0
    for x in xs:
        i = x * 40503 >> 3 & mask
        while keys[i] != -1 and keys[i] != x:
            i = (i + 1) & mask
            steps += 1
        keys[i] = x
        counts[i] += 1
    return (steps, max(counts))

# ---------------------------------------------------------------- numbers that every round makes from the last ones

def running(data: list[int], table: dict[int, int], m: int) -> tuple[int, int]:
    r, total = 7, 0
    for k in range(60000):
        r = (r * 48271 + 11) % 2147483647
        total += data[r % len(data)]
        if k % 7 == 3: continue
        total += table.get(r % m, -1)
    s = 1
    for k in range(60000):
        if k % 5 == 0: continue
        s = s * 69069 % 4294967296
        total += data[s % N - 5]             # also from the end of the list
    i = 0
    while i < 200000:
        total += data[i % N]
        i += data[i % N] % 9 + 1
    return (r, total)

def by_zero(data: list[int]) -> int:
    r, m, total = 5, 60000, 0
    for k in range(70000):
        r = (r * 16807) % 2147483647
        total += data[r % m]
        m -= 1
    return total

# ---------------------------------------------------------------- generators and exceptions

def picked(order: list[int], data: list[int]):
    for i in order:
        if data[i] % 3 == 0: yield data[i]
    table = {i: i + 1 for i in data}
    for i in order:
        if table.get(i, 0) % 11 == 0: yield -i

def protected(order: list[int], data: list[int]) -> tuple[int, int]:
    good = bad = 0
    for i in order:
        try:
            good += data[i * 2]
            if i % 1000 == 7: raise KeyError("x")
        except IndexError: bad += 1
        except KeyError: bad += 2
        finally: good += 1
    return (good, bad)

# ---------------------------------------------------------------- objects that are values, texts as keys, parts of lists

@dataclass
class Point:
    x: int
    y: int
    name: str
    def far(self) -> int: return self.x * 2 + len(self.name)

def points(order: list[int], ps: list[Point], maybe: list[Point | None], where: dict[int, Point]) -> tuple[int, int]:
    total = missing = 0
    for i in order:
        total += ps[i].far() + len(ps[ps[i].y].name)
        p = maybe[i]
        if p is None: missing += 1
        else: total += p.x + ps[p.y].x
        q = where.get(i)
        if q is not None: total += ps[q.y].y
    for p in ps: total += ps[p.y].x
    for p in maybe:
        if p is not None and p.name in ("p3", "p4"): total += ps[p.x].y
    return (missing, total)

# most of the texts have up to 15 bytes, some have more
def called(words: list[str], order: list[int], by: dict[str, Point]) -> tuple[int, int]:
    count: dict[str, int] = {}
    total = 0
    for i in order: count[words[i]] = count.get(words[i], 0) + 1
    for w in words:
        if w in by: total += by[w].x * count.get(w, 0)
    both = {(w, i % 3) for w, i in zip(words, order)}
    for i in order: total += int((words[i], i % 3) in both)
    return (len(count), total)

# pieces of up to 15 characters are texts without memory of their own
def pieces(text: str, size: int) -> tuple[int, int, int]:
    count: dict[str, int] = {}
    for i in range(len(text)): count[text[i:i + size]] = count.get(text[i:i + size], 0) + 1
    odd = 0
    for i in range(0, len(text), 7):
        if text[i - 9:i] in count: odd += 1
        if count.get(text[i:size - 4], 0) > 1: odd += 2
    return (len(count), odd, sum(n * len(k) for k, n in count.items() if n > 1))

def recent(keys: list[int], room: int) -> tuple[int, int]:
    cache: OrderedDict[int, int] = OrderedDict()
    hits = 0
    for k in keys:
        old = cache.get(k)
        if k % 16 == 0:
            if old is not None: del cache[k]
        elif old is not None:
            cache[k] = old + 1
            cache.move_to_end(k)
            hits += 1
        else:
            if len(cache) == room: cache.popitem(last=False)
            cache[k] = k % 1000
    return (hits, sum(k * n for k, n in cache.items()) % 1000003)

def parts(xs: list[int], data: list[int]) -> int:
    total = 0
    for x in xs[10:-10]: total += data[x]
    for x in reversed(xs[5:]): total = (total * 3 + data[data[x]]) % 1000003
    for x, y in zip(xs[1:], xs): total += data[x] - data[data[y]]
    return total

# the end of the list falls behind the place where the loop is
def backwards(xs: list[int], data: list[int], cut: int) -> tuple[int, int, int]:
    total = rounds = 0
    for x in reversed(xs):
        rounds += 1
        total += data[x]
        if rounds == cut: del xs[len(xs) // 3:]
        if rounds % 7 == 0: xs.pop()
    return (rounds, total, len(xs))

# ---------------------------------------------------------------- numbers that a field or a global variable passes on

class Random:
    def __init__(self, seed: int):
        self.state = seed
        self.calls = 0
    def next(self) -> int:
        self.state = self.state * 48271 % 2147483647
        self.calls += 1
        return self.state
    def below(self, n: int) -> int: return self.next() % n
class Ring:
    def __init__(self, items: list[int]):
        self.items = items
        self.at = 0
    def next(self) -> int:
        x = self.items[self.at]
        self.at = (self.at + 1) % len(self.items)
        return x
state = 99
def draw(n: int) -> int:
    global state
    state = (state * 1103515245 + 12345) % 2147483648
    return (state >> 7) % n

def graph(m: int, rng: Random) -> tuple[int, int, int]:
    adj: list[list[int]] = [[] for _ in range(N)]
    for _ in range(m):
        u, v = rng.below(N), rng.below(N)
        adj[u].append(v)
        if rng.next() % 3 == 0: adj[v].append(u)
    total = 0
    for _ in range(m):
        k = draw(N)
        total += len(adj[k]) * len(adj[draw(N)])
        if k % 1000 == 0: rng.state = k + 1
    return (sum(len(r) for r in adj), total, rng.next() + rng.calls)
def in_turn(a: list[int], b: list[int], rounds: int) -> int:
    global state
    ring, total = Ring(a), 0
    for k in range(rounds): total += b[ring.next()]
    while state > 0 and ring.at < N - 1:
        total += b[a[ring.at]]
        ring.at += 1
        if ring.at % 4096 == 0: state //= 2
    return total + ring.at

def main():
    a, b = numbers(N, 1), numbers(N, 2)
    print(through(a, b), broken(a, b, 80000, N), broken(a, b, 77777, -N - 1), broken(a, b, 12345, -1))
    print(shrinking(a[:], b[:]), cleared(a[:], b[:]))
    nodes = [Heavy(x, x % 9) if x % 4 == 0 else Node(x) for x in a]
    heavy = [n for n in nodes if isinstance(n, Heavy)]
    for k, n in enumerate(heavy):
        if k % 3: n.friend = heavy[b[k] % len(heavy)]
    for k, n in enumerate(nodes):
        if b[k] % 5: n.next = nodes[b[k]]
        if k % 50 == 0: n.kids = [nodes[a[k]], nodes[b[k]]]
    print(pairs(a, nodes[:20000], b), pairs(a, nodes[5:9], b), pairs(a, [], b))
    mixed = sorted(nodes, key=lambda n: n.value * 7919 % 10007)
    total = 0
    for n in mixed:
        total += n.weight()
        if isinstance(n, Heavy) and n.friend is not None: total += n.friend.value
        elif n.next is not None and n.next.next is not None: total += n.next.next.value
    print(total, sum(n.next.value for n in mixed if n.next), sum(len(n.kids) for n in reversed(mixed)))

    adj: list[list[int]] = [[] for _ in range(N)]
    for x, y in zip(a, b):
        adj[x].append(y)
        adj[y].append(x)
    start, ends = [0], []
    for row in adj:
        ends += row
        start.append(len(ends))
    print(round(rows(adj, [1.0 / (i + 1) for i in range(N)]), 9), flat(start, ends, b))
    print(counting(a), changing(a), attempt(absent, a))
    people = {x: n for x, n in zip(a, nodes)}
    for x in b[:20000]: people.pop(x, None)
    print(joined(b, people), attempt(joined, b, {}))
    print(search(adj, 3), search_deque({i: r for i, r in enumerate(adj)}, 3), by_levels(adj, 3), paths(adj, b, 3), stack(adj), head_and_tail(a, b), heaps(b))
    print(union(a, b), addressing(a), running(b, {i: i for i in range(0, N, 2)}, N), attempt(by_zero, b), attempt(running, b, {1: 2}, 0))
    ps = [Point(x, b[x], "p" + str(x % 9)) for x in a]
    print(points(b, ps, [None if x % 4 == 0 else ps[x] for x in b], {x: ps[x] for x in a[:30000]}))
    words = [("w" if x % 3 else "a word of more than fifteen bytes ") + str(x % 40000) for x in a]
    print(called(words, b, {w: p for w, p in zip(words, ps[:50000])}))
    dna = "".join(["ACGT"[x // 5000 % 4] for x in a])
    print(pieces(dna, 8), pieces(dna, 15), pieces(dna[:30000], 16), pieces(dna[:9], 4), pieces(dna[:40000] + "\u00e9" + dna[:9999], 9))
    print(recent([x * x // N for x in a + b], 20000), recent(a[:100], 7))
    print(parts(a, b), backwards(a[:], b, 100), backwards(a[:], b, N - 5000), backwards(a[:], b, 0))
    print(graph(3 * N, Random(7)), in_turn(a, b, 2 * N + 5), state)
    g = picked(a, b)
    print(sum(next(g) for _ in range(500)), sum(g), protected(a, b), attempt(through, [0, 1, 2], []), attempt(through, [], []))
main()
