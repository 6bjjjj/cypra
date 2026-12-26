# Memory of a round of a loop is given back at its end (compiler: effects/regions.rs, runtime: gc.c). What Python cannot show: values with
# references inside, threads, and that the collector really has nothing to do.
import os
extern def cy_gc_count() -> int

class Node:
    v: int
    left: Node? = None
    right: Node? = None
struct Tag:
    name: str
    n: int
    def rename(self, s: str): self.name = s + "!"
    def count(self): self.n += 1
enum Shape:
    Empty
    Named(name: str, sizes: list[int])
    Pair(a: Shape, b: Shape)

def tree(d: int) -> Node: return Node(d) if d == 0 else Node(d, tree(d - 1), tree(d - 1))
def size(n: Node?) -> int: return 0 if n is None else 1 + size(n.left) + size(n.right)
def total(s: Shape) -> int:
    match s:
        case Empty: return 1
        case Named(name, sizes): return len(name) + sum(sizes)
        case Pair(a, b): return total(a) + total(b)
def shape(i: int) -> Shape: return Shape.Pair(Shape.Named("s" + str(i), [i, 1]), Shape.Empty if i % 2 == 0 else Shape.Named("t", [2] * (i % 5)))
def garbage(n: int) -> int: return sum(size(tree(3)) + total(shape(i)) for i in range(n))

def values():
    tag, other = Tag("start", 0), Tag("other", 0)
    tags = [Tag("t" + str(i), i) for i in range(4)]
    last = Shape.Empty
    best: Shape? = None
    pair = ("none", 0)
    names: dict[str, Tag] = {}
    for i in range(50):
        garbage(3)
        tag.rename("tag" + str(i))
        other.count()
        tags[i % 4].name = "in list " + str(i)
        tags[i % 3].rename("method " + str(i))
        if i % 11 == 4: last = shape(i)
        if i == 7: best = Shape.Named("best" + str(i), [i] * 3)
        if i % 13 == 2: pair = ("pair" + str(i), i)
        names["k" + str(i % 5)] = Tag("d" + str(i), i)
    garbage(200)
    print(tag, other, tags, last, best, pair, names["k3"], len(names))

def quiet():
    keep = tree(15)                     # 1.5 MB that live on
    before = cy_gc_count()
    n = 0
    for i in range(3000): n += size(tree(9))    # 72 MB of garbage
    for i in range(20000):
        parts = [str(i + k) for k in range(12)]
        n += len(",".join(parts))
    print(n, size(keep), cy_gc_count() - before < 4 or os.getenv("CY_GC_STRESS") is not None)

def left_by_errors() -> int:
    n = 0
    for i in range(30000):              # the rounds that fail do not give their memory back
        try:
            t = tree(2)
            if i % 3 > 0: raise ValueError("no " + str(i))
            n += size(t)
        except ValueError as e: n += len(e.message)
    return n

def early(n: int) -> str:
    for i in range(100):
        a = ["x" + str(k) for k in range(20)]
        for j in range(3):
            b = [s + str(j) for s in a]
            if len(b) + i == n: return b[7] + "?"
            if j == 1: continue
            if i > 90: break
    return "end"

def work(k: int) -> int:
    n = 0
    for i in range(200): n += size(tree(5)) + total(shape(i + k))
    return n
def threads():
    tasks = [spawn work(k) for k in range(4)]
    print([t.join() for t in tasks])
    out = parallel [work(k) for k in range(8)]
    print(out)
    m = 0
    parallel for k in range(8): m += work(k)
    print(m)

values()
quiet()
print(left_by_errors(), early(25), early(1000))
threads()
