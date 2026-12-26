# An override called by the parent's __init__ reads a field of the subclass that is not set yet: AttributeError.
class A:
    n: int = 0
    def __init__(self):
        self.n = self.size()
    def size(self) -> int: return 0
class B(A):
    def __init__(self):
        super().__init__()
        self.items = [1, 2]
    def size(self) -> int: return len(self.items)
print(B().n)
