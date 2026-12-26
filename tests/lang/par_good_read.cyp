class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def use(m: M, p: P) -> int:
    m.k += p.n
    m.ps.append(P())
    m.ps[0].n += p.xs[0]
    return m.k
shared = P(3, [4])
out = [0] * 100
parallel for i in range(100): out[i] = use(M(), shared)
print(sum(out))
