# Functions that count or add up by calling themselves: the last call becomes a loop, and nobody can tell
class Node:
    def __init__(self, v: int, left: "Node | None" = None, right: "Node | None" = None) -> None:
        self.v = v
        self.left = left
        self.right = right

def build(depth: int, v: int) -> Node:
    if depth == 0: return Node(v)
    return Node(v, build(depth - 1, v * 2 - 5), build(depth - 1, v * 3 + 1))

def nodes(n: Node) -> int:
    if n.left and n.right: return 1 + nodes(n.left) + nodes(n.right)
    return 1
def nodes_after(n: "Node | None") -> int:
    if n is None: return 0
    return nodes_after(n.left) + nodes_after(n.right) + 1
def total(n: Node) -> int:
    s = n.v + 1
    if n.left: s += total(n.left)
    if n.right: s += total(n.right)
    return s
def one_line(n: "Node | None") -> int: return n.v + one_line(n.left) + one_line(n.right) if n else -3
def deepest(n: "Node | None", d: int, k: int) -> int:
    if n is None: return d * k
    if d % 2 == 0: return deepest(n.right, d + 1, k + d) + deepest(n.left, k, d + 1)
    return deepest(n.left, d + 1, k) + 7 + deepest(n.right, d + 1, d - k) + 2 + 3
def fib(n: int) -> int: return n if n < 2 else fib(n - 1) + fib(n - 2)
def swap(a: int, b: int, n: int) -> int:                     # the new arguments are computed from the old ones
    if n == 0: return a * 10 + b
    return a - b + swap(b, a + 1, n - 1)
def ways(xs: list[int], at: int, left: int) -> int:
    if left == 0: return 1
    if at == len(xs) or left < 0: return 0
    return ways(xs, at + 1, left) + ways(xs, at, left - xs[at])
def off_the_end(xs: list[int], at: int) -> int:
    if at == 7: return 0
    return xs[at] + off_the_end(xs, at + 1)
def rough(x: int) -> float: return 0.5 if x == 0 else x * 0.1 + rough(x - 1)     # floats stay in the order of the program
calls = 0
def noted(n: int) -> int:                                    # it changes something: every call happens once
    global calls
    calls += 1
    if n <= 0: return 1
    return noted(n - 1) + noted(n - 2)
class Pile:
    def __init__(self, xs: list[int]) -> None: self.xs = xs
    def sum(self, at: int) -> int:
        if at >= len(self.xs): return 0
        here = self.xs[at]
        return here + self.sum(at * 2 + 1) + self.sum(at * 2 + 2)

for d in (0, 1, 2, 5, 10):
    t = build(d, d - 3)
    print(d, nodes(t), nodes_after(t), total(t), one_line(t), deepest(t, 0, 1))
t = Node(5, None, Node(-6, Node(7), None))
print(nodes(t), nodes_after(t), total(t), one_line(t), deepest(t, 3, 4))
print([fib(k) for k in range(20)], [swap(3, k, k) for k in range(9)])
print(ways([1, 5, 10, 25, 50], 0, 100), ways([], 0, 3), ways([2], 0, 0))
try: print(off_the_end([1, 2, 3], 0))
except IndexError as e: print("IndexError", e)
print(off_the_end([1, 2, 3, 4, 5, 6, 7], 0), off_the_end([1, 2, 3], -3 + 10))
print(rough(50), noted(12), calls, Pile(list(range(-20, 300))).sum(0))
