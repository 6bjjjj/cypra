# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class H:
    ps: list[P]
    def __init__(self, p: P):
        t: list[P] = []
        t.append(p)
        self.ps = t
shared = P()
parallel for i in range(1000):
    h = H(shared)
    h.ps[0].n += 1
