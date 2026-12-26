# Old objects that a loop reaches in roundabout ways, and lists that hold the same object several times.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
class N:
    v: int
    next: "N | None"
    kids: "list[N]"
    seen: dict[int, int]
    def __init__(self, v: int):
        self.v = v
        self.next = None
        self.kids = []
        self.seen = {}
    def me(self) -> "N": return self
    def head(self) -> "N": return self.kids[0] if self.kids else self
def pick(a: N, b: N, c: bool) -> N: return a if c else b
def largest(ps: list[N]) -> N:
    m = ps[0]
    for p in ps:
        if p.v > m.v: m = p
    return m
def world(n: int) -> list[N]:
    ps = [N(i) for i in range(n)]
    for i in range(n):
        ps[i].next = ps[(i + 1) % n]
        ps[i].kids = [ps[(i * 3) % n], ps[0]]
    return ps
def show(t: str, ps: list[N]): print(t, [p.v for p in ps], [len(p.kids) for p in ps][:9], [len(p.seen) for p in ps][:9])
def detours():
    n = 41
    ps = world(n)
    for i in range(n):
        m = [ps[i], ps[(i + 1) % n]]
        m[0].v = work(i)
    show("list 0", ps)
    for i in range(n):
        m = [ps[i], ps[(i + 1) % n]]
        m[1].v += work(i)
    show("list 1", ps)
    for i in range(n):
        for q in [ps[i], ps[(i * 7 + 1) % n]]: q.v = q.v * 2 % 1009 + work(i)
    show("for in", ps)
    for i in range(n):
        q = ps[i] if i % 3 else ps[0]
        q.v = q.v + work(i)
    show("cond", ps)
    for i in range(n): pick(ps[i], ps[1], i % 2 == 0).v += work(i)
    show("pick", ps)
    for p in ps: p.me().v += work(p.v)
    show("me", ps)
    for p in ps: p.head().v += work(p.v)
    show("head", ps)
    for p in ps:
        nx = p.next
        if nx is not None: nx.v = (nx.v + p.v) % 10007 + work(p.v)
    show("next", ps)
    for p in ps:
        for k in p.kids: k.v = (k.v + work(p.v)) % 10007
    show("kids", ps)
    for i in range(n): ps[i].seen[i % 3] = work(i)
    show("dicts", ps)
    for i in range(n): ps[i].kids.append(ps[(i + 2) % n])
    show("append", ps)
    for i in range(n):
        a, b = ps[i], ps[(i + 5) % n]
        a.v, b.v = b.v, a.v + work(i)
    show("swap", ps)
    for i in range(n): largest(ps).v = work(i) - i
    show("largest", ps)
    d = {i: ps[i] for i in range(n)}
    for i in range(n): d[i % 7].v += work(i)
    show("dict", ps)
    t = [(ps[i], i) for i in range(n)]
    for p, k in t: p.v += work(k)
    show("tuples", ps)
    for i in range(n): t[i][0].v -= work(i)
    show("tuple place", ps)
    order = [(i * 5) % n for i in range(n)]
    for i in order: ps[i].v += work(i)
    show("order", ps)
    for i in range(n): ps[order[i]].v += work(i)
    show("through order", ps)
    twice = [0] * n
    for i in range(n): twice[order[i] // 2] += work(i)
    print(twice)
    last = ps[0]
    for p in ps:
        last.v += work(p.v)
        last = p
    show("last", ps)
    g = [[work(i * j) for j in range(6)] for i in range(n)]
    for i in range(n):
        row = g[i]
        other = g[(i + 1) % n]
        for j in range(6): row[j] += other[j]
    print(sum([sum(r) for r in g]), g[3])
    for i in range(n):
        row = g[i] if i % 2 else g[0]
        row[0] += work(i)
    print([r[0] for r in g])
    same = [g[0]] * 5 + g[:20]
    for r in same: r[1] = r[1] * 2 % 1009 + work(r[0])
    print(g[:3])
    for i in range(20): g[i], g[i + 1] = g[i + 1], g[i]
    print(g[0], g[20])
    keep: list[list[int]] = []
    for r in g: keep.append(r)
    keep[2][2] = -5
    print(g[2])
    fs = [lambda k: k + i for i in range(5)]
    xs = [0] * n
    def put(i: int, v: int): xs[i // 2] += v
    for i in range(n): put(i, work(i))
    print(xs[:9], len(fs))
def bump_all(t):
    for p, k in t: p.v = p.v * 3 % 1009 + work(k)
def bump_list(ps: list[N]):
    for p in ps: p.v = p.v * 3 % 1009 + work(p.v)
def bump_place(ps: list[N], n: int):
    for i in range(n): ps[i].v = ps[i].v * 3 % 1009 + work(i)
def bump_rows(g: list[list[int]]):
    for r in g: r[0] = r[0] * 3 % 1009 + work(r[1])
def bump_two(ps: list[N], qs: list[N]):
    for i in range(len(ps)): ps[i].v = qs[i].v * 3 % 1009 + work(i)
def bump_col(xs: list[int], w: int, h: int):
    for x in range(w):
        for y in range(h): xs[y * w + x] = xs[y * w + x] * 3 % 1009 + work(x)
def several_times():
    n = 40
    ps = world(n)
    bump_all([(p, p.v) for p in ps])
    show("different", ps)
    bump_all([(ps[i // 2], i) for i in range(n)])
    show("twice", ps)
    bump_all([(ps[0], i) for i in range(n)])
    show("one", ps)
    bump_list(ps[:20] + ps[:20])
    show("list twice", ps)
    bump_place(ps[5:] + ps[:9], n)
    show("place twice", ps)
    bump_place([ps[n - 1 - i] for i in range(n)], n)
    show("reversed", ps)
    bump_two(ps, ps)
    show("same", ps)
    bump_two(ps, ps[1:] + ps[:1])
    show("shifted", ps)
    bump_two(ps, world(n))
    show("other", ps)
    g = [[i, i * 2] for i in range(n)]
    bump_rows(g)
    bump_rows(g + g[3:4])
    bump_rows([g[i % 7] for i in range(n)])
    print(g)
    xs = [i for i in range(40 * 11)]
    bump_col(xs, 40, 11)
    print(xs)
    try: bump_place(ps[:10], 20)
    except IndexError: print("outside")
    show("outside", ps)
detours()
several_times()
