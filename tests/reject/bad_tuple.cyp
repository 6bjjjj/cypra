# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
shared = (1, [P()])
parallel for i in range(1000):
    a, b = shared
    b[0].n += 1
