# objects, freed by the garbage collector
import sys
MIN_DEPTH = 4

class Node:
    value: int? = None                   # only leaves have one
    left: Node? = None
    right: Node? = None
    hash: int? = None

    def compute(self):
        if self.hash is not None: return
        if self.value is not None: self.hash = self.value
        elif self.left and self.right:
            self.left.compute()
            self.right.compute()
            self.hash = self.left.get_hash() + self.right.get_hash()
    def get_hash(self) -> int: return self.hash ?? -1
    def check(self) -> bool:
        if self.hash is None: return False
        if self.value is not None: return True
        if self.left and self.right: return self.left.check() and self.right.check()
        return False

def make(depth: int) -> Node:
    if depth == 0: return Node(value=1)
    return Node(left=make(depth - 1), right=make(depth - 1))

def tree(depth: int) -> Node:
    t = make(depth)
    t.compute()
    return t

def main():
    max_depth = max(MIN_DEPTH + 2, int(sys.argv[1]))
    stretch = tree(max_depth + 1)
    print(f"stretch tree of depth {max_depth + 1}\t root hash: {stretch.get_hash()} check: {str(stretch.check()).lower()}")
    long_lived = make(max_depth)
    for depth in range(MIN_DEPTH, max_depth + 1, 2):
        n = 1 << (max_depth - depth + MIN_DEPTH)
        print(f"{n}\t trees of depth {depth}\t root hash sum: {sum(tree(depth).get_hash() for _ in range(n))}")
    long_lived.compute()
    print(f"long lived tree of depth {max_depth}\t root hash: {long_lived.get_hash()} check: {str(long_lived.check()).lower()}")
main()
