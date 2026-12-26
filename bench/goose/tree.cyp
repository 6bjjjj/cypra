# class nodes with optional children
from rng import xs_next, xs_mod
DEPTH = 20                               # BENCH_N
PASSES = 8

class TNode:
    v: int
    l: TNode? = None
    r: TNode? = None

def build(depth: int, seed: u64) -> TNode:
    n = TNode(xs_mod(seed, 1000))
    if depth > 0:
        n.l = build(depth - 1, xs_next(seed))
        n.r = build(depth - 1, xs_next(seed +% 1))
    return n

# the pass number is mixed into every node, so that the passes are different computations
def sum_tree(n: TNode, p: int) -> int:
    t = n.v ^ p
    if n.l: t += sum_tree(n.l, p)
    if n.r: t += sum_tree(n.r, p)
    return t

def main():
    root = build(DEPTH, 12345)
    print((1 << (DEPTH + 1)) - 1)
    print(sum(sum_tree(root, p) for p in range(PASSES)))
main()
