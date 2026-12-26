# Allocate and forget: texts, lists, dicts, sets, tuples and objects of all sizes.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

class Node:
    name: str
    kids: list[Node]
    up: Node?
    def __init__(self, name: str, up: Node?):
        self.name = name
        self.kids = []
        self.up = up
def tree(d: int, up: Node?) -> Node:
    n = Node(f"node {d} with a name of more than fifteen bytes", up)
    if d > 0:
        for i in range(3): n.kids.append(tree(d - 1, n))
    return n
def count(n: Node) -> int: return 1 + sum([count(k) for k in n.kids])
def main():
    rounds, kept = 0, tree(4, None)
    sizes = [1, 10, 100, 1000, 10000, 100000, 1000000]
    while go():
        k = sizes[rounds % 7]
        xs = [i * rounds for i in range(k)]
        d = {i: str(i) for i in range(min(k, 20000))}
        s = {f"key {i}" for i in range(min(k, 20000))}
        pairs = [(i, str(i), [i]) for i in range(min(k, 20000))]
        text = ",".join(str(x) for x in xs[:50000])
        if len(xs) != k or len(text.split(",")) != min(k, 50000) or len(d) != min(k, 20000) or len(s) != len(d) or pairs[-1][2][0] != len(d) - 1: print("WRONG")
        t = tree(5, None)          # its objects know one another in a circle
        if count(t) != 364: print("WRONG")
        if rounds % 50 == 0: kept = t
        rounds += 1
    if count(kept) < 100: print("WRONG")
    print("rounds", rounds)
