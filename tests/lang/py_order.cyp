# The value of an assignment is evaluated first, then the object and the index of the target, each once; what an operator or a call takes is evaluated from left to right.
from __future__ import annotations
class V:
    def __init__(self, n: int):
        self.n = n
        self.xs = [0, 0, 0, 0]
        self.d = {0: 0}
        self.v2 = [[0, 0], [0, 0]]
        self.t = 0
        self.kids: list[V] = []
    def __getitem__(self, i: int) -> int: return self.xs[i]
    def __setitem__(self, i: int, v: int): self.xs[i] = v
    @property
    def p(self) -> int: return self.t
    @p.setter
    def p(self, v: int): self.t = v
log: list[str] = []
top = V(0)
top.kids = [V(1), V(2)]
def f(k: str, n: int) -> int:
    log.append(k)
    return n
def o(k: str) -> V:
    log.append(k)
    return top.kids[0]
def l(k: str) -> list[int]:
    log.append(k)
    return top.xs
def d(k: str) -> dict[int, int]:
    log.append(k)
    return top.d
def show(n: int):
    print(n, " ".join(log))
    log.clear()
o("o")[f("i", 1)] = f("v", 2)
show(1)
o("o").p = f("v", 2)
show(2)
o("o").n = f("v", 2)
show(3)
l("l")[f("i", 1)] = f("v", 2)
show(4)
d("d")[f("i", 1)] = f("v", 2)
show(5)
o("o")[f("i", 1)] += f("v", 2)
show(6)
o("o").p += f("v", 2)
show(7)
l("l")[f("i", 1)] += f("v", 2)
show(8)
d("d")[f("i", 1)] += f("v", 2)
show(9)
l("l")[f("i", 1)], o("o")[f("j", 1)] = f("v", 2), f("w", 3)
show(10)
o("a").n = o("b").p = l("c")[f("i", 0)] = f("v", 3)
show(11)
top.v2[f("i", 1)][f("j", 0)] = f("v", 2)
show(12)
top.v2[f("i", 1)][f("j", 0)] -= f("v", 2)
show(13)
l("l")[f("i", 1):f("j", 2)] = [f("v", 2)]
show(14)
print(f("a", 1) + f("b", 2) * f("c", 3), f("x", 1) < f("y", 2) < f("z", 3), f("q", 3) in [f("r", 1), f("s", 2)])
show(15)
x = {f("k", 1): f("v", 2), f("k2", 3): f("v2", 4)}
show(16)
x = {f("k", i): f("v", i) for i in range(f("n", 2))}
show(17)
print(f("t", 1) if f("c", 0) else f("e", 2), f("a", 0) or f("b", 1), f("a", 0) and f("b", 1))
show(18)
def g(a: int, b: int = 2, *r: int, k: int = 0) -> int: return a + b + k
g(f("a", 1), k=f("k", 2), b=f("b", 3))
show(19)
g(f("a", 1), f("b", 2), f("c", 3), k=f("k", 2))
show(20)
max(f("a", 1), f("b", 2), f("c", 3))
show(21)
l("l")[f("i", 1):f("j", 3):f("s", 1)]
show(22)
print(f"{f('a', 1)} {f('b', 2)}", "%d %d" % (f("c", 1), f("d", 2)), "{} {}".format(f("e", 1), f("g", 2)))
show(23)
l("l").append(f("a", 1))
l("l").insert(f("i", 0), f("v", 1))
show(24)
for l("l")[f("i", 0)] in [f("a", 1), f("b", 2)]: pass
show(25)
del l("l")[f("i", 0)]
del d("d")[f("i", 1)]
show(26)
assert f("a", 1) == 1, str(f("m", 1))
show(27)
print(isinstance(f("a", 1), int), divmod(f("a", 7), f("b", 2)), pow(f("a", 7), f("b", 2), f("c", 5)), round(f("a", 7) / f("b", 2), f("c", 1)))
show(28)
y, (z, w) = f("a", 1), (f("b", 2), f("c", 3))
show(29)
class W:
    def __init__(self, n: int): self.n = n
    def __iadd__(self, w: W) -> W:
        self.n += w.n
        return self
class Two:
    def __init__(self):
        self.w = W(1)
        self.ws = [W(2), W(3)]
two = Two()
def t(k: str) -> Two:
    log.append(k)
    return two
t("t").w += W(f("v", 5))
show(30)
t("t").ws[f("i", 1)] += W(f("v", 5))
print(two.w.n, [w.n for w in two.ws])
show(31)
rows = [[V(7), V(8)], [V(9), V(6)]]
rows[f("i", 1)][f("j", 0)][f("k", 2)] = f("v", 4)
rows[f("i", 1)][f("j", 0)].p = f("v", 4)
rows[f("i", 1)][f("j", 0)].p += f("v", 4)
print(rows[1][0].xs, rows[1][0].t)
show(32)
def swap() -> int:
    top.kids.reverse()
    log.append("swap")
    return 40
top.kids[0].p = swap()
top.kids[0][1] = swap()
top.kids[0].p += swap()
top.kids[0][1] += swap()
print([(q.n, q.t, q.xs) for q in top.kids])
show(33)
class Box:
    def __contains__(self, n: int) -> bool: return n == 5
def box(k: str) -> Box:
    log.append(k)
    return Box()
print(f("v", 5) in box("b"), f("v", 5) not in box("b"))
x = {**{0: 0}, f("k", 1): f("v", 2), **{5: f("w", 6)}, f("k", 3): f("v", 4)}
print(x)
show(34)
many = [1, 2, 3, 4]
many[1], *rest = many
print(many, rest)
many = [1, 2, 3, 4]
*many[:1], many[2], y = many
print(many, y)
many[0], (many[1], many[2]), _ = [7, many[:2], 8]
print(many)
# what a generator expression loops over is evaluated when it is made, the elements when they are asked for
def made(k: str):
    g = (f("e", x) for x in range(f(k, 3)))
    log.append("made")
    return g
print(next(made("n")))
show(35)
z = zip(l("l"), [f("m", 5), 6])
log.append("made")
print(next(z), list(z), list(z))
show(36)
print(f("v", 1) in (f("a", 1), f("b", 2), f("c", 3)), f("v", 1) not in (1, f("b", 2)), f("v", 9) in range(f("a", 10), f("b", 20)))
show(37)
def broken(x: int, xs: list[int]) -> bool: return x in (0, xs[x])
try: print(broken(0, []))
except IndexError: print("IndexError")
