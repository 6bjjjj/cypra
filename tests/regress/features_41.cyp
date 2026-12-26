# EXPECTED: Python's order, see each line
# ACTUAL:   wrong order for reflected operators, swapped <, struct method on xs[a(1)], slice store, nested format spec
log: list[str] = []
def a(n: int) -> int:
    log.append(str(n))
    return n
class R:
    n: int
    def __radd__(self, o: int) -> int: return o + self.n
    def __gt__(self, o: R) -> bool: return self.n > o.n
def r(n: int) -> R:
    log.append("r" + str(n))
    return R(n)
def show(s: str):
    print(s, " ".join(log))
    log.clear()
z = a(1) + r(2)
show("reflected")
b = r(1) < r(2)
show("swapped <")
xs = [0, 0, 0]
xs[a(1)] = a(2)
show("store: Python evaluates 2 1")
xs[a(1)] += a(2)
show("aug: Python 1 2")
struct S:
    n: int
    def add(self, k: int): self.n += k
ss = [S(0), S(0), S(0)]
ss[a(1)].add(a(2))
show("struct method: Python 1 2")
d = {a(1): a(2), a(3): a(4)}
show("dict: Python 1 2 3 4")
def f(x: int, y: int = 0, z: int = 0) -> int: return x
f(z=a(1), y=a(2), x=a(3))
show("kwargs: Python 1 2 3")
xs[a(0)], xs[a(1)] = a(2), a(3)
show("tuple store: Python 2 3 0 1")
q = a(1) if a(0) else a(2)
show("cond: Python 0 2")
t = f"{a(1)}{a(2):{a(3)}}"
show("fstr: 1 2 3")
xs[a(0):a(2)] = [a(5)]
show("slice store: Python 5 0 2")
w = a(1) < a(2) < a(3)
show("chain: 1 2 3")
