# Binarytrees: builds a full binary tree and adds up its nodes; as linked objects and as an arena (one list, links are indices)
from bench import Benchmark, config_i64, run_benchmarks

class TreeNode:
    item: int
    left: TreeNode? = None
    right: TreeNode? = None

def build(item: int, depth: int) -> TreeNode:
    node = TreeNode(item)                            # before its children, as in the other languages: so they lie in memory as they are visited
    if depth > 0:
        step = 1 << (depth - 1)
        node.left = build(item - step, depth - 1)
        node.right = build(item + step, depth - 1)
    return node

def total(node: TreeNode) -> int:
    n = node.item + 1
    if node.left: n += total(node.left)
    if node.right: n += total(node.right)
    return n

class Obj(Benchmark):
    depth: int = 0
    def prepare(self): self.depth = config_i64(self.name, "depth")
    def run(self, iteration: int): self.result = self.result +% u32(total(build(0, self.depth)))

struct ArenaNode:
    item: int
    left: int = -1
    right: int = -1

class Arena(Benchmark):
    depth: int = 0
    nodes: list[ArenaNode] = []

    def build(self, item: int, depth: int) -> int:
        index = len(self.nodes)
        self.nodes.append(ArenaNode(item))
        if depth > 0:
            step = 1 << (depth - 1)
            left = self.build(item - step, depth - 1)
            right = self.build(item + step, depth - 1)
            self.nodes[index].left = left
            self.nodes[index].right = right
        return index

    def total(self, index: int) -> int:
        node = self.nodes[index]
        n = node.item + 1
        if node.left >= 0: n += self.total(node.left)
        if node.right >= 0: n += self.total(node.right)
        return n

    def prepare(self): self.depth = config_i64(self.name, "depth")
    def run(self, iteration: int):
        self.nodes = []
        self.build(0, self.depth)
        self.result = self.result +% u32(self.total(0))

def benchmarks() -> dict[str, Benchmark]: return {"Binarytrees::Obj": Obj(), "Binarytrees::Arena": Arena()}
if __name__ == "__main__": run_benchmarks(benchmarks())
