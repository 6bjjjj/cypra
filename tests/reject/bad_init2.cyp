# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class H:
    p: P
    def __init__(self, p: P): self.p = p
shared = P()
parallel for i in range(1000):
    h = H(shared)
    h.p.n += 1
