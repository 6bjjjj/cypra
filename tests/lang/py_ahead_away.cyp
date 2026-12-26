# loops over many objects that do not lie one behind the other and look ahead; the same functions with short lists, and with numbers, flags,
# tuples and captured variables in what they look at
import random

class Leaf:
    weight: float
    tag: int
    def __init__(self, weight: float, tag: int): self.weight, self.tag = weight, tag

class Node:
    leaf: Leaf
    others: list[Leaf]
    total: float
    def __init__(self, leaf: Leaf):
        self.leaf = leaf
        self.others = []
        self.total = 0.0
    def add(self, rate: float) -> float:
        s = 0.0
        for o in self.others: s += o.weight * rate
        self.total += s
        return s

def plain(nodes: list[Node]) -> float:
    s = 0.0
    for n in nodes: s += n.leaf.weight
    return s
def parts(nodes: list[Node], a: int, b: int) -> int:
    s = 0
    for n in nodes[a:b]:
        if n.leaf.tag % 3 == 1: continue
        s += n.leaf.tag
        if s > 10 ** 9: break
    return s
def by_index(nodes: list[Node], order: list[int], step: int) -> int:
    s = 0
    for i in range(0, len(order), step): s += nodes[order[i]].leaf.tag * (i % 7)
    return s
def backwards(nodes: list[Node]) -> int:
    s = 0
    for i, n in enumerate(reversed(nodes)): s += n.leaf.tag ^ i
    return s
def pairs(a: list[Node], b: list[Node], rate: float) -> float:
    s = 0.0
    for x, y in zip(a, b): s += x.leaf.weight * y.leaf.weight * rate
    return s
def captured(nodes: list[Node], k: int) -> int:
    count = 0
    def one(limit: int) -> int:
        nonlocal count
        for n in nodes:
            if n.leaf.tag < limit: count += k
        return count
    return one(100) + one(1000)
def lazily(nodes: list[Node]):
    for n in nodes:
        yield n.leaf.tag
def tuples(rows: list[tuple[Leaf, int]]) -> int:
    s = 0
    for leaf, k in rows: s += leaf.tag * k
    return s
def nested(nodes: list[Node]) -> float:
    s = 0.0
    for n in nodes:
        for o in n.others: s += o.weight
        s -= n.total
    return s

def main():
    r = random.Random(7)
    for size in [0, 1, 2, 9, 31, 33, 700, 40000]:
        leaves = [Leaf(r.randrange(1000) / 8, r.randrange(5000)) for _ in range(size)]
        mixed = leaves[:]
        r.shuffle(mixed)
        nodes = [Node(l) for l in mixed]
        for k, n in enumerate(nodes): n.others = mixed[k:k + k % 5]
        r.shuffle(nodes)
        order = list(range(size))
        r.shuffle(order)
        got = 0.0
        for n in nodes: got += n.add(0.5)
        print(size, got, plain(nodes), parts(nodes, 1, size - 1), by_index(nodes, order, 1), by_index(nodes, order, 3))
        print(backwards(nodes), pairs(nodes, nodes[::-1], 0.25), captured(nodes, 3), sum(lazily(nodes)), tuples([(l, i % 5) for i, l in enumerate(mixed)]), nested(nodes))
main()
