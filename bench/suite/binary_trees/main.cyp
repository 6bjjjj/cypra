# Binary trees (the benchmarks game program): builds and walks millions of small trees, while one big tree stays alive.


class Node:
    def __init__(self, left=None, right=None):
        self.left = left
        self.right = right


def make_tree(depth):
    if depth == 0:
        return Node()
    return Node(make_tree(depth - 1), make_tree(depth - 1))


def check_tree(node):
    if node.left is None or node.right is None:
        return 1
    return 1 + check_tree(node.left) + check_tree(node.right)


def main():
    min_depth = 4
    max_depth = 18
    stretch_depth = max_depth + 1
    print(f"stretch tree of depth {stretch_depth}\t check: {check_tree(make_tree(stretch_depth))}")

    long_lived_tree = make_tree(max_depth)
    for depth in range(min_depth, max_depth + 1, 2):
        iterations = 2 ** (max_depth - depth + min_depth)
        check = 0
        for _ in range(iterations):
            check += check_tree(make_tree(depth))
        print(f"{iterations}\t trees of depth {depth}\t check: {check}")
    print(f"long lived tree of depth {max_depth}\t check: {check_tree(long_lived_tree)}")
