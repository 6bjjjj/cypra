# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
struct St:
    xs: list[int] = []
    def push(self, x: int): self.xs.append(x)
shared = St()
parallel for i in range(1000):
    t = shared
    t.push(i)
