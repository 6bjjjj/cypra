# one reused arena of 8-byte structs, u32 links
MAXDEPTH = 17                            # BENCH_N
MINDEPTH = 4

struct TNode:                            # a link of 0 means no child: slot 0 stays empty
    l: u32
    r: u32

@inline
def add(pool: list[TNode], l: u32, r: u32) -> u32:
    pool.append(TNode(l, r))
    return u32(len(pool) - 1)

# children before their parent; the lowest levels need no calls
def make(pool: list[TNode], depth: int) -> u32:
    if depth == 0: return add(pool, 0, 0)
    if depth == 1: return add(pool, add(pool, 0, 0), add(pool, 0, 0))
    if depth == 2: return add(pool, add(pool, add(pool, 0, 0), add(pool, 0, 0)), add(pool, add(pool, 0, 0), add(pool, 0, 0)))
    return add(pool, make(pool, depth - 1), make(pool, depth - 1))

# the last call as a loop
def check(pool: list[TNode], n: u32) -> int:
    count = 1
    while True:
        t = pool[n]
        if t.l == 0 or t.r == 0: return count
        count += 1 + check(pool, t.l)
        n = t.r

# build, check, discard: the next tree overwrites this one
def tree_check(pool: list[TNode], depth: int) -> int:
    pool.clear()
    pool.append(TNode(0, 0))
    return check(pool, make(pool, depth))

def main():
    pool: list[TNode] = []
    print(tree_check(pool, MAXDEPTH + 1))    # the stretch tree
    long_lived: list[TNode] = [TNode(0, 0)]
    root = make(long_lived, MAXDEPTH)
    for d in range(MINDEPTH, MAXDEPTH + 1, 2):
        iters = 1 << (MAXDEPTH - d + MINDEPTH)
        print(iters, d, sum(tree_check(pool, d) for _ in range(iters)), sep="\n")
    print(check(long_lived, root))
main()
