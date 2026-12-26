# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def same(p: P) -> P: return p
shared = P()
parallel for i in range(1000):
    q = same(shared)
    q.n += 1
