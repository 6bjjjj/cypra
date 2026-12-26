# Stacks in 'while stack:' loops that look ahead: lists that change, shrink and are exchanged under them, other names for the stack, keys, generators, threads, and a counter beside the stack
import threading, math
from dataclasses import dataclass
N = 60000
class Node:
    def __init__(self, k: int): self.k = k; self.next: list[int] = [k * 7 % N, k * 11 % N]; self.child: Node | None = None
class Big:
    def __init__(self): self.nodes: list[Node | None] = [Node(k) if k % 5 else None for k in range(N)]; self.stack: list[int] = []; self.seen: list[bool] = [False] * N
    def walk(self, s: int) -> int:
        self.stack.append(s); n = 0
        while self.stack:
            u = self.stack.pop()
            if self.seen[u]: continue
            self.seen[u] = True; n += u
            x = self.nodes[u]
            if x is None: continue
            for v in x.next:
                if not self.seen[v]: self.stack.append(v)
            if n % 1001 == 0: self.stack = self.stack[:]
            if n % 777 == 0: self.nodes = list(self.nodes)
        return n
b = Big(); print(b.walk(1), b.walk(2), b.walk(3))
# the table the elements lead to becomes empty, shorter, another one, and the same as the stack
def shrinking(stack: list[int], adj: list[list[int]]) -> str:
    t = 0
    try:
        while stack:
            i = stack.pop()
            t += len(adj[i])
            if i % 3 == 0: adj.pop()
            if len(stack) == 100: adj.clear()
    except IndexError as e: return f"{t} {len(stack)} {e}"
    return f"{t} {len(stack)}"
print(shrinking([k * 13 % N for k in range(3000)], [[k] * (k % 4) for k in range(N)]))
def itself(s: list[int]) -> int:
    t = 0
    while s:
        i = s.pop()
        if s: t += s[s[i % len(s)] % len(s)]
        if i % 1000 == 5: s.reverse()
        if i % 1000 == 7: s.sort()
        if i % 1000 == 9: s.insert(0, i + 1)
        if i % 1000 == 11: s.extend(s[:3])
        if len(s) > 90000: s.clear()
    return t
print(itself([k * 7919 % N for k in range(N)]))
def alias(a: list[int], w: list[list[int]]) -> int:
    b = a; t = 0
    while a:
        i = b.pop(); t += w[i][i & 1]
        if a and i % 9 == 0: t -= w[a.pop()][0]
        if i % 5000 == 1: b = []; b.append(3); a = b
    return t
w2 = [[k, k + 1] for k in range(N)]
print(alias([k * 17 % N for k in range(N)], w2))
# negative places, places at the limits of 64 bits, sized numbers
def ends(s: list[int], w: list[list[int]]) -> int:
    t = 0
    while s:
        i = s.pop()
        try: t += w[i][0]
        except IndexError: t += 1
    return t
print(ends([-1, -N, -N - 1, 9223372036854775807, -9223372036854775807 - 1, N, N - 1, 0, 2**62, -2**62] * 3, w2))
def over(s: list[int], w: list[list[int]]) -> int:
    t = 0
    while s:
        i = s.pop()
        try: t += w[(i * 2 + 1) % N][0]
        except OverflowError: t -= 5
    return t
print(over([5, 7, 2**61, 9, -3, -2**61, 1], w2))
# division by nothing and shifts in the place of a later round
def divides(s: list[tuple[int, int]], w: list[list[int]]) -> int:
    t = 0
    while s:
        a, b = s.pop()
        if b == 0: t += 1; continue
        t += w[a // b % N][0] + w[a % b % N][1]
    return t
print(divides([(k, k % 5 - 2) for k in range(5000)] + [(-9223372036854775807 - 1, 1), (7, 0), (1, 0)], w2))
def floats(s: list[float], w: list[list[float]]) -> float:
    t = 0.0
    while s:
        f = s.pop()
        if f != f or f in (math.inf, -math.inf): t += 0.5; continue
        t += w[int(f) % N][0] * (1.0 if math.copysign(1.0, f) > 0 else -1.0)
    return t
print(floats([1.5, math.nan, -0.0, math.inf, 0.0, -math.inf, 1e18, -1e18, 5e-324, 2.5, 3.0], [[k / 3] for k in range(N)]))
# texts and tuples as keys, with letters that are not ASCII
def words(s: list[str], d: dict[str, list[str]]) -> int:
    t = 0; seen: set[str] = set()
    while s:
        x = s.pop()
        if x in seen: continue
        seen.add(x)
        for y in d.get(x, []): t += len(y); s.append(y)
        if len(seen) == 9000: d[x + "é"] = [x]; d.pop(x, None)
    return t + len(seen)
def name(k: int) -> str: return f"ключ-ß-{k}-語 of a long name" if k % 2 else f"{k}é"
print(words([name(1), "", name(0)], {name(k): [name(k * 2 + 1), name(k * 3 % 20000)] for k in range(20000)}))
@dataclass(frozen=True)
class P:
    x: int
    y: int
def grid(s: list[P], cost: dict[P, int]) -> int:
    t = 0
    while s:
        p = s.pop()
        if p not in cost: continue
        t += cost[p]; del cost[p]
        s.append(P(p.x + 1, p.y)); s.append(P(p.x, p.y + 1)); s.append(P(p.x - 1, p.y))
    return t
print(grid([P(0, 0)], {P(x, y): x * y for x in range(150) for y in range(150)}))
# None in the stack, objects, a chain of objects that ends
def objects(s: list[Node | None], w: list[list[int]]) -> int:
    t = 0
    while s:
        n = s.pop()
        if n is None: t += 1; continue
        t += w[n.k][0]
        if n.child is not None: t += w[n.child.k][1]; s.append(n.child)
    return t
ns: list[Node | None] = [Node(k) if k % 3 else None for k in range(4000)]
for k in range(4000):
    n = ns[k]
    if n is not None and k % 2: n.child = Node(k // 2)
print(objects(ns, w2))
# leaves in the middle, else, return, nested, generators, closures, recursion
def leaves(s: list[int], w: list[list[int]], stop: int) -> tuple[int, int]:
    t = 0
    while s:
        i = s.pop()
        if i == stop: break
        if i == stop + 1: return -t, len(s)
        try: t += w[i][0]
        finally: t += 1
    else: t += 1000000
    return t, len(s)
print(leaves([4, 3, 2, 1], w2, 3), leaves([4, 3, 2, 1], w2, 2), leaves([4, 3], w2, 9), leaves([], w2, 9), leaves([1], w2, 0))
def walk(s: list[int], w: list[list[int]]):
    while s:
        i = s.pop(-1); x = w[i]
        got = yield_len(x)
        yield got + x[0]
def yield_len(x: list[int]) -> int: return len(x)
st = [5, 6, 7]; g = walk(st, w2); out: list[int] = []
for x in g:
    out.append(x)
    if len(out) == 2: st.append(59999); st.append(8)
    if len(out) == 4: st.clear()
print(out)
def deep(s: list[int], w: list[list[int]], n: int) -> int:
    t = 0
    while s:
        i = s.pop(); t += w[i][0]
        if n and i % 4 == 0: t += deep(s, w, n - 1)
    return t
print(deep([k * 3 % N for k in range(5000)], w2, 50))
def closure(n: int) -> int:
    s = [k * 5 % N for k in range(n)]; w = [[k] for k in range(N)]; t = 0
    def drop():
        nonlocal w
        w = w[: len(w) // 2]
    def one() -> int:
        nonlocal t
        i = s.pop()
        if i == 100: drop()
        if i < len(w): t += w[i][0]
        return i
    while s: one()
    return t
print(closure(9000))
# two stacks, two elements in a round, a stack inside a stack
def two(a: list[int], b: list[int], w: list[list[int]]) -> int:
    t = 0
    while a and b:
        i = a.pop(); j = b.pop(); t += w[i][0] - w[j][1]
        if j % 3 == 0 and a: t += w[a.pop()][0]
        if i % 10 == 0: a, b = b, a
    return t
print(two([k * 3 % N for k in range(4000)], [k * 7 % N for k in range(4100)], w2))
def inner(ss: list[list[int]], w: list[list[int]]) -> int:
    t = 0
    while ss:
        while ss[-1]: t += w[ss[-1].pop()][0]
        ss.pop()
    return t
print(inner([[(k * j) % N for j in range(k % 7)] for k in range(3000)], w2))
# a counter and a stack in the same loop
def slots(free: list[int], order: list[int], data: list[int], to: list[int]) -> int:
    i = 0; t = 0
    while free and i < len(order):
        k = free.pop(); to[k] = data[order[i]]; t += k ^ to[k]; i += 1
        if i % 1000 == 0: free.append(k)
    return t + i
print(slots([k * 7 % N for k in range(N)], [k * 11 % N for k in range(N)], list(range(N)), [0] * N))
def rng(s: list[int], w: list[int], n: int) -> int:
    x = 1; t = 0
    while s:
        k = s.pop(); x = (x * 1103515245 + 12345) & 0x7fffffff; t += w[x % N] + w[k]
        if x % 3 == 0 and n: s.append(x % N); n -= 1
    return t
print(rng([k * 7 % N for k in range(N)], list(range(N)), 1000))
# threads take turns at a lock
lock = threading.Lock(); work = [k * 7 % N for k in range(4000)]; done: list[int] = []
def worker():
    while work:
        with lock:
            try: i = work.pop()
            except IndexError: break
            done.append(w2[i][0])
            if i % 100 == 3: work.append(i + 1)
ts = [threading.Thread(target=worker) for _ in range(4)]
for t in ts: t.start()
for t in ts: t.join()
print(len(done), sum(done))
# rubbish in between, so that the collector runs and moves
def rubbish(s: list[int], w: list[list[int]]) -> int:
    t = 0
    while s:
        i = s.pop(); w[i] = [i, t & 255]; t += w[(i * 31) % N][1] + len([0] * (i % 50))
        if i % 97 == 0: w = [x[:] for x in w[:N // 2]] + w[N // 2:]
        if t % 50 == 0: s.append(i // 2 + 1)
        if t > 2000000: break
    return t
print(rubbish([k * 13 % N for k in range(3000)], [x[:] for x in w2]))
print(sum(len(leaves([k], w2, 5)) for k in range(100)))
