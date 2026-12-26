# the arenas of binarytrees_tuned, on all cores
import sys
from binarytrees_tuned import MIN_DEPTH, Node, check, check_trees, make
PARTS = 16                               # the trees of a depth are divided into so many jobs

def main():
    max_depth = max(MIN_DEPTH + 2, int(sys.argv[1]))
    depths = range(MIN_DEPTH, max_depth + 1, 2)
    jobs = [(max_depth + 1, 1)] + [(d, (1 << (max_depth - d + MIN_DEPTH)) // PARTS) for d in depths for _ in range(PARTS)]
    long_lived = [Node(0, 0)]
    root = make(long_lived, max_depth)
    checks = parallel [check_trees(depth, n) for depth, n in jobs]
    print(f"stretch tree of depth {max_depth + 1}\t check: {checks[0]}")
    for i, depth in enumerate(depths):
        print(f"{1 << (max_depth - depth + MIN_DEPTH)}\t trees of depth {depth}\t check: {sum(checks[1 + i * PARTS:1 + (i + 1) * PARTS])}")
    print(f"long lived tree of depth {max_depth}\t check: {check(long_lived, root)}")
