# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def g(p: P):
    yield 1
    p.n += 1
    yield 2
shared = P()
parallel for i in range(1000):
    for x in g(shared): pass
