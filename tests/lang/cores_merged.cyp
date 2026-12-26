# Loops on all cores together with what the compiler does by itself: enums that are values, objects without a header, lists in objects and in registers,
# passes over a list that are joined to one, generators on the stack.
enum Token:
    Num(v: int)
    Name(t: str)
    Op(c: str, prec: u8)
    End
enum Expr:
    Lit(v: float)
    Var(name: str)
    Add(a: Expr, b: Expr)
    Mul(a: Expr, b: Expr)
struct Pos:
    x: f32
    y: f32
class Leaf:
    left: Leaf?
    right: Leaf?
class Grid:
    cells: list[int]
    marks: list[u8]
    size: int
    def __init__(self, n: int):
        self.cells = [0] * 16
        self.marks = []
        self.size = n
    def get(self, i: int) -> int: return self.cells[i & 15]
    def set(self, i: int, v: int): self.cells[i & 15] = v
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def token(n: int) -> Token:
    k = work(n) % 4
    if k == 0: return Token.Num(work(n))
    if k == 1: return Token.Name(f"name{n}" if n % 2 else f"a name with more than fifteen bytes {n}")
    if k == 2: return Token.Op("+-*/"[n % 4], u8(n % 9))
    return Token.End
def weigh(t: Token) -> int:
    match t:
        case Num(v): return v
        case Name(s): return len(s) * 1000
        case Op(c, p): return ord(c) + int(p)
        case End: return -1
def expr(d: int, n: int) -> Expr:
    if d == 0: return Expr.Lit(work(n) / 4) if n % 2 else Expr.Var(f"v{n % 5}")
    return Expr.Add(expr(d - 1, n * 2), expr(d - 1, n * 2 + 1)) if n % 3 else Expr.Mul(expr(d - 1, n + 1), expr(d - 1, n + 2))
def value(e: Expr) -> float:
    match e:
        case Lit(v): return v
        case Var(s): return float(len(s))
        case Add(a, b): return value(a) + value(b)
        case Mul(a, b): return value(a) * value(b) / 100
def tree(d: int) -> Leaf: return Leaf(tree(d - 1), tree(d - 1)) if d > 0 else Leaf(None, None)
def size(t: Leaf?) -> int: return 0 if t is None else 1 + size(t.left) + size(t.right)
def grid(n: int) -> Grid:
    g = Grid(n)
    for i in range(20): g.set(i, work(n + i))
    for i in range(n % 7): g.marks.append(u8(i))
    return g
def evens(n: int):
    for i in range(n):
        if i % 2 == 0: yield i
def main():
    n = 90
    ts = [token(i) for i in range(n)]
    print(ts[:6], sum([weigh(t) for t in ts]))
    out: list[Token] = []
    for i in range(n):
        t = token(i * 3)
        if weigh(t) > 100: out.append(t)
    print(len(out), out[:3])
    count: dict[int, int] = {}
    for t in ts:
        w = weigh(t) + work(3)
        count[w % 7] = count.get(w % 7, 0) + 1
    print(count)
    es = [expr(4, i) for i in range(30)]
    print([value(e) for e in es][:5])
    total = 0.0
    for e in es: total += value(e)
    print(total)
    print([size(tree(i % 8)) for i in range(40)])
    trees = [tree(i % 6) for i in range(40)]
    print(sum([size(t) for t in trees]))
    gs = [grid(i) for i in range(n)]
    print(sum([g.get(3) + len(g.marks) for g in gs]), gs[8].cells)
    for g in gs:
        for i in range(16): g.set(i, g.get(i) + work(i))
    print(gs[5].cells, gs[89].cells[:4])
    for i in range(n): gs[i].marks.append(u8(work(i) % 200))
    print([int(x) for x in gs[6].marks])
    ps = [Pos(f32(work(i)), 0.5) for i in range(n)]
    print(sum([int(p.x * p.y) for p in ps if p.x > 1.0]))
    xs = [work(i) for i in range(n)]
    print(sum([x * 2 for x in xs if x % 3 == 0]), max([x - i for i, x in enumerate(xs)]))
    sq = [x * x for x in xs]
    big = [x for x in sq if x > 1000]
    print(len(big), sum(big))
    print([sum([k * i for k in evens(20)]) for i in range(20)])
    counts = [0] * 10
    for i in range(n):
        word: list[int] = []
        for k in range(work(i) % 13): word.append(k * i)
        counts[i % 10] += len(word) + sum(word)
    print(counts)
    fields = [[work(i + j) for j in range(3)] for i in range(n)]
    acc = 0
    for f in fields:
        a, b, c = f[0], f[1], f[2]
        acc += a * b - c
    print(acc)
    try:
        for i in range(n): ts[i] = Token.Num(100 // (60 - i))
    except ZeroDivisionError as e: print(e, ts[58:62])
main()
class Board:
    cells: list[int]
    row: list[int]
    def __init__(self, n: int):
        self.cells = [n, n + 1, n + 2, n + 3]
        self.row = [0] * 8
        for i in range(8): self.row[i] = work(n + i)
def pick(b: Board, k: int) -> list[int]: return b.cells if k % 2 else b.row
def inside():
    # lists that are a part of their object, handed over from one core to another
    d: dict[int, list[int]] = {}
    e: list[Board] = []
    for i in range(40):
        b = Board(i)
        xs = pick(b, work(i))
        d[i] = xs
        if i % 3 == 0: print(xs, xs[1], len(xs))
        e.append(b)
    d[7].append(5)
    print(d[7], d[8], sum([len(x) for x in d.values()]))
    for b in e: b.cells[0] += b.row[7]
    print([b.cells[0] for b in e], e[3].row, e[3].cells)
inside()
def table():
    # formatted output in the ordered part
    for i in range(30):
        x = work(i)
        if x % 5 == 0: print(f"{i:4}|{x:<8}|{x / 7:.2f} s|{'n' + str(x):>9}|{x:{4 + i % 3}}")
table()
