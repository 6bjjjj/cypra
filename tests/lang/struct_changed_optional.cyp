struct S:
    n: int = 0
struct W:
    o: S? = S()
    def set(self, v: int):
        if self.o is not None: self.o.n = v
class B:
    def __init__(self): self.w = W()
    @property
    def p(self) -> W: return self.w
b = B()
b.p.set(4)
print(b.w.o!.n)   # 4
