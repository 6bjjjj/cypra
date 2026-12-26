# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
shared = {"a": P()}
def poke(d: dict[str, P]):
    for v in d.values(): v.n += 1
parallel for i in range(1000): poke(shared)
