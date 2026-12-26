# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def mk(d: int, p: P) -> M:
    if d == 0: return M(p)
    return mk(d - 1, p)
shared = P()
parallel for i in range(1000):
    m = mk(3, shared)
    if m.p is not None: m.p.n += 1
