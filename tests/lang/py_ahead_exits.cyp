# loops that look ahead over many objects, with everything that such a loop can have around it: lists that change under the loop, exits in the middle,
# exceptions, generators, closures, threads, recursion, None in the chain, numbers of all widths, a loop inside of a loop with the same names
import random, threading

class Leaf:
    weight: float
    tag: int
    next: "Leaf | None"
    def __init__(self, weight: float, tag: int): self.weight, self.tag, self.next = weight, tag, None

class Node:
    leaf: Leaf | None
    others: list[Leaf]
    name: str
    pair: tuple[Leaf, int]
    flag: bool
    def __init__(self, leaf: Leaf, name: str):
        self.leaf = leaf
        self.others = [leaf]
        self.name = name
        self.pair = (leaf, leaf.tag)
        self.flag = leaf.tag % 2 == 0

class Holder:
    nodes: list[Node]
    order: list[int]
    def __init__(self, nodes: list[Node], order: list[int]): self.nodes, self.order = nodes, order
    def fields(self) -> int:
        s = 0
        for i in self.order: s += self.nodes[i].pair[1]
        return s
    def swaps(self, other: "Holder") -> int:
        s = 0
        for n in self.nodes:
            s += n.pair[0].tag
            if s % 97 == 0: self.nodes, other.nodes = other.nodes, self.nodes
        return s
    def total(self, depth: int) -> int:
        s = 0
        for n in self.nodes:
            if n.leaf is not None: s += n.leaf.tag
        return s + (self.total(depth - 1) if depth > 0 else 0)

def with_none(nodes: list[Node]) -> int:
    s = 0
    for n in nodes:
        l = n.leaf
        if l is None: s -= 1
        else:
            s += l.tag
            if l.next is not None: s += l.next.tag * 3
    return s
def shrinks(nodes: list[Node]) -> int:
    s = 0
    for n in nodes:
        s += n.pair[0].tag
        if n.flag: nodes.pop()
    return s
def grows(nodes: list[Node], most: int) -> int:
    s = 0
    for n in nodes:
        s += n.pair[0].tag
        if len(nodes) < most: nodes.append(nodes[s % len(nodes)])
    return s
def clears(nodes: list[Node], at: int) -> int:
    s = 0
    for i, n in enumerate(nodes):
        s += n.pair[0].tag
        if i == at: nodes.clear()
    return s
def replaces(nodes: list[Node], other: list[Node]) -> int:
    s = 0
    for i in range(len(nodes)):
        s += nodes[i].pair[0].tag
        if i % 1000 == 999: nodes = other
    return s
def index_error(nodes: list[Node], order: list[int]) -> int:
    s = 0
    try:
        for i in order: s += nodes[i].pair[0].tag
    except IndexError as e:
        print("caught", e, s)
    finally:
        s += 1
    return s
def raises(nodes: list[Node], when: int) -> int:
    s = 0
    for n in nodes:
        s += n.pair[0].tag
        if s > when: raise ValueError(f"{s} is too much")
    return s
def leaves_early(nodes: list[Node], when: int) -> tuple[int, str]:
    for i, n in enumerate(nodes):
        if n.pair[0].tag == when: return i, n.name
    else:
        return -1, "nothing: é世界"
def in_steps(nodes: list[Node], a: int, b: int, c: int) -> int:
    s = 0
    for i in range(a, b, c): s = (s * 31 + nodes[i].pair[0].tag) % 1000003
    return s
def reads_text(nodes: list[Node]) -> int:
    s = 0
    for n in nodes: s += len(n.name) + ord(n.name[-1])
    return s
def two_loops(a: list[Node], b: list[Node]) -> int:
    s = 0
    for n in a:
        s += n.pair[0].tag
    for n in b:
        s ^= n.pair[0].tag
    for n in a:
        s += n.pair[0].tag
    return s
def rows(grid: list[list[Node]]) -> int:
    s = 0
    for row in grid:
        for n in row:
            if n.pair[0].tag == 13: break
            s += n.pair[0].tag
        else:
            s += 1
    return s
def gen(nodes: list[Node], stop: int):
    k = 0
    for n in nodes:
        k += 1
        if k == stop: return
        yield n.pair[0].tag if n.leaf is not None else -k
def from_closure(nodes: list[Node]) -> int:
    count, order = 0, nodes
    def step(k: int) -> int:
        nonlocal count, order
        for n in order:
            count += n.pair[0].tag * k
            if count % 1009 == 0: order = nodes[::-1]
        return count
    f = lambda k: sum(n.pair[0].tag for n in order) * k
    return step(2) + f(3) + step(-1)
def floats(nodes: list[Node], w: list[float]) -> float:
    s = 0.0
    for n, x in zip(nodes, w): s += n.pair[0].weight * x
    return s
def by_dict(d: dict[int, Node], keys: list[int]) -> int:
    s = 0
    for k in keys: s += d[k].pair[0].tag
    for k, n in d.items(): s += n.pair[0].tag ^ k
    for n in d.values(): s -= n.pair[0].tag
    return s
def far_apart(nodes: list[Node], order: list[int]) -> int:
    s, n = 0, len(order)
    for i in range(n): s += nodes[order[n - 1 - i]].pair[0].tag * nodes[order[i]].pair[1]
    return s
def edge(nodes: list[Node], first: int) -> int:
    s = 0
    for i in range(first, first + 40):
        j = i - first
        if j < len(nodes): s += nodes[j].pair[0].tag + (i & 7)
    return s

def make(size: int, r: random.Random) -> list[Node]:
    leaves = [Leaf(r.randrange(1000) / 8, r.randrange(5000)) for _ in range(size)]
    for a, b in zip(leaves, leaves[1:]): a.next = b
    r.shuffle(leaves)
    nodes = [Node(l, "n" * (l.tag % 40) + ("é" if l.tag % 3 else "z")) for l in leaves]
    for k, n in enumerate(nodes):
        if k % 5 == 0: n.leaf = None
        n.others = leaves[k:k + k % 4]
    r.shuffle(nodes)
    return nodes

def main():
    r = random.Random(11)
    for size in [0, 1, 13, 24, 25, 26, 33, 65, 2100, 30000]:
        nodes = make(size, r)
        order = list(range(size))
        r.shuffle(order)
        h, g = Holder(nodes[:], order), Holder(nodes[::-1], order)
        print(size, h.fields(), h.swaps(g), h.total(2), g.total(0), with_none(nodes), two_loops(nodes, h.nodes))
        print(shrinks(nodes[:]), grows(nodes[:], size + 50) if size else 0, clears(nodes[:], size // 2), replaces(nodes, nodes[::-1]))
        print(index_error(nodes, order + [size]), index_error(nodes, order + [-1, -size - 1] if size else [0]), leaves_early(nodes, 13), leaves_early(nodes, -1))
        for when in [100, 10 ** 12]:
            try: print(raises(nodes, when))
            except ValueError as e: print("ValueError", e)
        print(in_steps(nodes, 0, size, 1), in_steps(nodes, size - 1, -1, -1), in_steps(nodes, size - 1, 0, -7), in_steps(nodes, 0, size, 5), reads_text(nodes))
        print(rows([nodes[k:k + k % 60] for k in range(0, size, 50)]), sum(gen(nodes, 20)), sum(gen(nodes, -1)), from_closure(nodes))
        print(floats(nodes, [float("inf") if i == size - 1 else -0.0 for i in range(size)]), floats(nodes, [i / 7 for i in range(size + 3)]), by_dict({k: n for k, n in enumerate(nodes)}, order), far_apart(nodes, order))
        print(edge(nodes, 2 ** 30), edge(nodes, -2 ** 30), edge(nodes, 0))
        got = [0] * 4
        def work(k: int): got[k] = with_none(nodes) + two_loops(nodes, nodes) * k + h.fields()
        ts = [threading.Thread(target=work, args=(k,)) for k in range(4)]
        for t in ts: t.start()
        for t in ts: t.join()
        print(got)
main()
