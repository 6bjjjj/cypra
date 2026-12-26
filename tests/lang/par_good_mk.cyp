class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def mk(p: P) -> M:
    m = M()
    m.k = p.n
    return m
shared = P(5)
out = [0] * 100
parallel for i in range(100):
    m = mk(shared)
    m.k += 1
    m.ps.append(P(1))
    m.ps[0].n += 1
    out[i] = m.k
print(sum(out))
