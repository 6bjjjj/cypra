# the arena with 32-bit numbers and room reserved for all nodes
from bench import Benchmark, config_i64, run_benchmarks

struct ArenaNode:
    item: i32
    left: i32 = -1
    right: i32 = -1

def build(nodes: list[ArenaNode], item: int, depth: int) -> int:
    index = len(nodes)
    nodes.append(ArenaNode(i32(item)))
    if depth > 0:
        step = 1 << (depth - 1)
        left = build(nodes, item - step, depth - 1)
        nodes[index].left = i32(left)
        right = build(nodes, item + step, depth - 1)
        nodes[index].right = i32(right)
    return index

def total(nodes: list[ArenaNode], index: int) -> int:
    node = nodes[index]
    n = int(node.item) + 1
    if node.left >= 0: n += total(nodes, node.left)
    if node.right >= 0: n += total(nodes, node.right)
    return n

class Arena(Benchmark):
    depth: int = 0
    nodes: list[ArenaNode] = []
    def prepare(self): self.depth = config_i64(self.name, "depth")
    def run(self, iteration: int):
        self.nodes = []
        self.nodes.reserve((2 << self.depth) - 1)
        build(self.nodes, 0, self.depth)
        self.result = self.result +% u32(total(self.nodes, 0))

def benchmarks() -> dict[str, Benchmark]: return {"Binarytrees::Arena": Arena()}
if __name__ == "__main__": run_benchmarks(benchmarks())
