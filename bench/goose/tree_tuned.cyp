# arena of 12-byte structs, u32 links, exact reserve
from rng import xs_next, xs_mod
DEPTH = 20                               # BENCH_N
PASSES = 8

struct TNode:                            # a link of 0 means no child: slot 0 stays empty
    v: i32
    l: u32
    r: u32

# children first, so that every link points backwards
def build(pool: list[TNode], depth: int, seed: u64) -> u32:
    v = i32(xs_mod(seed, 1000))
    if depth == 0:
        pool.append(TNode(v, 0, 0))
    else:
        l = build(pool, depth - 1, xs_next(seed))
        r = build(pool, depth - 1, xs_next(seed +% 1))
        pool.append(TNode(v, l, r))
    return u32(len(pool) - 1)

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
