# Tables of constants: read, copied, joined, sorted, stored and compared; and tables that only look constant.
class Moves:
    def __init__(self) -> None:
        self.straight: list[int] = [1, -1, 16, -16]
        self.diagonal: list[int] = [17, 15, -15, -17]
        self.around: list[int] = self.straight + self.diagonal
        self.none: list[int] = []
        self.ways: list[list[int]] = [[], self.straight, self.diagonal, self.around, self.around.copy()]
        self.sorted: list[int] = [3, 1, 2]
        self.sorted.sort()
        self.changed: list[int] = [1, 2, 3]
        self.held: list[list[int]] = [[1, 2], [3, 4]]
    def reach(self, kind: int) -> int:
        t = 0
        for d in self.ways[kind]: t = t * 5 + d
        for d in self.around: t += d * kind
        for d in self.none: t += 1000
        return t + len(self.ways[kind]) + self.straight[2] + self.diagonal[-1]
m = Moves()
print([m.reach(k) for k in range(5)], m.ways[4] is m.around, m.ways[3] is m.around, m.ways[-1])
print(m.sorted, [x for x in m.sorted], m.sorted[0])
def touch(xs: list[int]) -> None: xs[1] = 20
touch(m.changed)
print([x for x in m.changed], m.changed[1])
for row in m.held: row[0] = 9
print(m.held, [x for r in m.held for x in r])
def walk(kind: int) -> int:
    r = 0
    for w in range(-1, 3):
        try:
            for d in m.ways[w + kind]: r += d * w
        except IndexError: r += 100000
    return r
print(walk(0), walk(4))
def item(i: int) -> str: return ["zero", "one", "two"][i]
print(item(0), item(-1), [item(k) for k in (1, 2)])
NAMES = ["n", "e", "s", "w"]
STEPS = [(0, 1), (1, 0), (0, -1), (-1, 0)]
def path(text: str) -> tuple[int, int]:
    x, y = 0, 0
    for c in text:
        for i, n in enumerate(NAMES):
            if n == c:
                dx, dy = STEPS[i]
                x += dx
                y += dy
    return x, y
print(path("nneesw"), [a + b for a, b in STEPS], len(STEPS))
class Counter:
    def __init__(self) -> None:
        self.seen: list[int] = [0] * 10
        self.best: list[int] = [-1, -1]
    def add(self, v: int) -> None:
        self.seen[v] += 1
        if self.best[0] < 0 or self.seen[v] > self.seen[self.best[0]]: self.best = [v, self.best[0]]
cs = [Counter() for _ in range(3)]
for i in range(60): cs[i % 3].add(i * i % 10)
print([c.seen for c in cs], [c.best for c in cs])
class Node:
    def __init__(self, v: int) -> None:
        self.v = v
        self.kids: list[int] = [0, 0]
    def __eq__(self, o: "Node") -> bool: return self.kids == o.kids
nodes = [Node(i) for i in range(1000)]
for i, n in enumerate(nodes):
    if i: nodes[(i - 1) // 2].kids[(i - 1) % 2] = i
lists = [n.kids for n in nodes]
nodes = nodes[:10]
print(sum(k[0] + k[1] for k in lists), nodes[0] == nodes[1], Node(1) == Node(2), lists[3])
def big(n: int) -> int:
    keep: list[list[int]] = []
    junk: list[str] = []
    for i in range(n):
        o = Node(i)
        o.kids[1] = i
        keep.append(o.kids)
        junk = [str(j) for j in range(50)]
    return sum(k[1] for k in keep) + len(junk)
print(big(20000))
