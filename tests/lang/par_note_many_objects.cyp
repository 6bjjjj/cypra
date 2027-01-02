# more objects than the search looks at: the loop runs in order, because the list may be one of them
class Node:
    def __init__(self, k: int): self.xs = [k]
class World:
    def __init__(self, n: int): self.nodes = [Node(k) for k in range(n)]
def fill(w: World, out: list[int]):
    parallel for i in range(4): out[i] = w.nodes[i].xs[0] + len(w.nodes)
out = [0] * 4
fill(World(1000), out)
print(out)
fill(World(1200000), out)
print(out)
