struct S:
    n: int = 0
struct W:
    s: S = S()
    @property
    def inner(self) -> S: return self.s
    def set(self, v: int): self.inner.n = v
class B:
    def __init__(self): self.w = W()
    @property
    def p(self) -> W: return self.w
b = B()
b.p.set(12)
print(b.w.s.n)   # 12
