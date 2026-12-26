# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class S(P):
    ys: list[f64] = []
class K:
    a: P
def poke(k: K):
    a = k.a
    if isinstance(a, S): a.ys.append(1.0)
shared = K(S())
parallel for i in range(1000): poke(shared)
