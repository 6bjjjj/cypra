# EXPECTED: 5 (Python: class level defaults exist already)
# ACTUAL:   access violation
struct P:
    s: str
class A:
    n: int = 0
    def __init__(self):
        self.n = self.size()
    def size(self) -> int: return 0
class B(A):
    p: P = P("abc")
    items: list[int] = [1, 2]
    def size(self) -> int: return len(self.items) + len(self.p.s)
print(B().n)
