# arena of 12-byte structs, parent before children
from rng import xs_next, xs_mod
DEPTH = 20                               # BENCH_N
PASSES = 8

struct TNode:                            # a link of 0 means no child: slot 0 stays empty
    v: i32
    l: u32
    r: u32

# parent first, the order in which the walk visits the nodes: it reads the memory from one end to the other
def build(pool: list[TNode], depth: int, seed: u64) -> u32:
    n = len(pool)
    pool.append(TNode(i32(xs_mod(seed, 1000)), 0, 0))
    if depth > 0:
        pool[n].l = build(pool, depth - 1, xs_next(seed))
        pool[n].r = build(pool, depth - 1, xs_next(seed +% 1))
    return u32(n)

def sum_tree(pool: list[TNode], n: u32, p: int) -> int:
    t = pool[n]
    s = t.v ^ p
    if t.l != 0: s += sum_tree(pool, t.l, p)
    if t.r != 0: s += sum_tree(pool, t.r, p)
    return s

def main():
    pool: list[TNode] = []
    pool.reserve(1 << (DEPTH + 1))
    pool.append(TNode(0, 0, 0))
    root = build(pool, DEPTH, 12345)
    print(len(pool) - 1)
    print(sum(sum_tree(pool, root, p) for p in range(PASSES)))
main()
