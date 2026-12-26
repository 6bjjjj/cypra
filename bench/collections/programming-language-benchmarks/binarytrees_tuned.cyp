# one arena of 8-byte structs, u32 links
import sys
MIN_DEPTH = 4

struct Node:                             # the places of the children; 0 means none: place 0 stays empty
    left: u32
    right: u32

@inline
def add(pool: list[Node], left: u32, right: u32) -> u32:
    pool.append(Node(left, right))
    return u32(len(pool) - 1)

# children before their parent
def make(pool: list[Node], depth: int) -> u32:
    if depth == 0: return add(pool, 0, 0)
    return add(pool, make(pool, depth - 1), make(pool, depth - 1))

def check(pool: list[Node], at: u32) -> int:
    n = pool[at]
    if n.left == 0 or n.right == 0: return 1
    return 1 + check(pool, n.left) + check(pool, n.right)

# The nodes of `count` trees that are built, checked and forgotten: the next one uses the same memory
def check_trees(depth: int, count: int) -> int:
    pool: list[Node] = []
    pool.reserve(2 << depth)             # 2^(depth + 1) - 1 nodes and place 0
    total = 0
    for _ in range(count):
        pool.clear()
        pool.append(Node(0, 0))
        total += check(pool, make(pool, depth))
    return total

def main():
    max_depth = max(MIN_DEPTH + 2, int(sys.argv[1]))
    print(f"stretch tree of depth {max_depth + 1}\t check: {check_trees(max_depth + 1, 1)}")
    long_lived = [Node(0, 0)]
    root = make(long_lived, max_depth)
    for depth in range(MIN_DEPTH, max_depth + 1, 2):
        n = 1 << (max_depth - depth + MIN_DEPTH)
        print(f"{n}\t trees of depth {depth}\t check: {check_trees(depth, n)}")
    print(f"long lived tree of depth {max_depth}\t check: {check(long_lived, root)}")
