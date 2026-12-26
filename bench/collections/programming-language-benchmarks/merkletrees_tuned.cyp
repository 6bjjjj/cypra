# small objects, freed by the garbage collector
import sys
MIN_DEPTH = 4

# The rules want a node to be an object of its own, no arena. This one has 32 bytes of fields instead of 48.
class Node:
    left: Node? = None                   # a leaf has no children and the value 1
    right: Node? = None
    hash: int = 0
    value: i32 = 0
    has_value: bool = False
    has_hash: bool = False

    def compute(self) -> int:
        if not self.has_hash:
            if self.left and self.right: self.hash = self.left.compute() + self.right.compute()
            else: self.hash = int(self.value)
            self.has_hash = True
        return self.hash
    def check(self) -> bool:
        if not self.has_hash: return False
        if self.left and self.right: return self.left.check() and self.right.check()
        return self.has_value

def make(depth: int) -> Node:
    if depth == 0: return Node(value=1, has_value=True)
    return Node(make(depth - 1), make(depth - 1))

def main():
    max_depth = max(MIN_DEPTH + 2, int(sys.argv[1]))
    stretch = make(max_depth + 1)
    print(f"stretch tree of depth {max_depth + 1}\t root hash: {stretch.compute()} check: {str(stretch.check()).lower()}")
    long_lived = make(max_depth)
    for depth in range(MIN_DEPTH, max_depth + 1, 2):
        n = 1 << (max_depth - depth + MIN_DEPTH)
        print(f"{n}\t trees of depth {depth}\t root hash sum: {sum(make(depth).compute() for _ in range(n))}")
    print(f"long lived tree of depth {max_depth}\t root hash: {long_lived.compute()} check: {str(long_lived.check()).lower()}")
main()
