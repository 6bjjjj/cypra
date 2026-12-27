# The value of an assignment is known before its place is looked for: when the place calls something, when both raise, and when a := changes a name.
from typing import Optional
log: list[str] = []
def t(x: int) -> int:
    log.append(str(x))
    return x
class Node:
    tags: list[int]
    name: str
    opt: Optional[int]
    pair: tuple[int, int]
    ratio: float
    def __init__(self) -> None:
        self.tags = []
        self.name = ""
        self.opt = None
        self.pair = (0, 0)
        self.ratio = 0.0
        self.n = 0
    def show(self) -> str: return f"{self.tags} {self.name!r} {self.opt} {self.pair} {self.ratio} {self.n}"
class Pool:
    def __init__(self) -> None:
        self.nodes: list[Node] = []
        self.count = 0
        self.label = "none"
        self.last = [0]
        self.data = [0, 0, 0, 0, 0, 0]
        self.buf = [1, 2]
        self.rows = [[0, 0, 0] for _ in range(3)]
        self.d: dict[int, int] = {}
    def new(self) -> Node:
        self.count += 1
        self.label = f"n{self.count}"
        self.last = [self.count, self.count]
        self.nodes.append(Node())
        return self.nodes[-1]
    def take(self) -> int:
        at = self.count
        self.count += 1
        self.buf = [self.count * 10, self.count * 10 + 1]
        return at
def fields() -> None:
    p = Pool()
    p.new().tags = [p.count, p.count + 1]
    p.new().tags = p.last
    p.new().name = p.label
    p.new().opt = p.count
    p.new().pair = (p.count, len(p.nodes))
    p.new().ratio = p.count / 2
    p.new().name += p.label
    p.new().n = p.count
    p.new().n = p.nodes[-1].n + 100
    sizes = [10 * k for k in range(20)]
    p.new().n = sizes[p.count]
    for n in p.nodes: print(n.show())
def lists() -> None:
    p = Pool()
    for _ in range(2):
        p.data[p.take():p.count] = p.buf
        print(p.data, p.buf, p.count)
    p.rows[p.take() % 3][p.take() % 3] = p.count
    p.d[p.take()] = p.count
    p.rows[0][p.take() % 3:] = p.buf
    print(p.rows, p.d, p.count)
    x, p.rows[p.take() % 3][0] = p.count, p.count + 1
    print(x, p.rows)
def names() -> None:
    z = 5
    xs = [9, 8, 7, 6]
    xs[(z := 1):(z := 2)] = [z, z]
    print(xs, z)
    xs[z] = (z := 0)
    xs[(z := 3)] = z
    print(xs, z)
    a: list[int] = []
    b: list[int] = []
    a, b = [1] * 2, (a := [2] * 2)
    print(a, b)
    c, d = [1], [len(c := [7, 8])]
    print(c, d)
    p, q = [x for x in range(3)], [y for y in range(2)]
    p, q = q, p
    print(p, q)
    i = 0
    ys = [10, 20, 30]
    i, ys[i] = 2, 99
    ys[i], i = i, ys[i]
    print(i, ys)
class Table:
    def __init__(self) -> None: self.rows: dict[int, int] = {}
    def __setitem__(self, k: int, v: int) -> None: self.rows[k] = v
def calls() -> None:
    n = Node()
    n.tags = [1, 2, 3]
    def me(k: int) -> Node:
        t(k)
        return n
    me(1).n = t(2)
    me(3).tags[t(4) - 4] = t(5)
    me(6).n += t(8)
    me(9).tags[t(0)] += t(10)
    me(11).n, me(12).tags[t(1)] = t(13), t(14)
    n.tags[t(0):t(1)] = [t(15), t(16)]
    print(n.n, n.tags, " ".join(log)); log.clear()
    d = {t(1): t(2), t(3): t(4)}
    d[t(5)] = t(6)
    d[t(5)] += t(7)
    print(d, " ".join(log)); log.clear()
    m = Table()
    z = 7
    m[(z := 2)] = z
    print(m.rows, z)
def errors(k: int) -> None:
    b = [Node()]
    zero, xs, d = 0, [1], {"k": 1}
    if k == 0: b[5].n = 1 // zero
    elif k == 1: xs[5] = 1 // zero
    elif k == 2: d["no"] += 1 // zero
    elif k == 3: b[d["no"]].n = xs[4]
    elif k == 4: xs[7:d["z"]] = xs[:d["y"]]
    elif k == 5: xs[d["a"]] = d["b"]
    elif k == 6: xs[xs[9]] += 1 // zero
    elif k == 7: b[9].tags = [d["c"]]
    elif k == 8: b[8].name = str(1 // zero)
    elif k == 9: b[7].tags[3] = d["e"]
fields()
lists()
names()
calls()
for k in range(10):
    try: errors(k)
    except (ArithmeticError, LookupError, AttributeError) as e: print(k, type(e).__name__, e)
