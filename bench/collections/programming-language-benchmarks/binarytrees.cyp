# objects, freed by the garbage collector
import sys
MIN_DEPTH = 4

class Node:
    left: Node? = None
    right: Node? = None

def make(depth: int) -> Node:
    if depth == 0: return Node()
    return Node(make(depth - 1), make(depth - 1))

def check(n: Node) -> int:
    if n.left and n.right: return 1 + check(n.left) + check(n.right)
    return 1

def main():
    max_depth = max(MIN_DEPTH + 2, int(sys.argv[1]))
    print(f"stretch tree of depth {max_depth + 1}\t check: {check(make(max_depth + 1))}")
    long_lived = make(max_depth)
    for depth in range(MIN_DEPTH, max_depth + 1, 2):
        n = 1 << (max_depth - depth + MIN_DEPTH)
        print(f"{n}\t trees of depth {depth}\t check: {sum(check(make(depth)) for _ in range(n))}")
    print(f"long lived tree of depth {max_depth}\t check: {check(long_lived)}")
main()
