from math import sqrt, inf, nan, isnan, exp, fabs, hypot
def show(name: str, f):
    try: print(name, f())
    except ValueError as e: print(name, "domain")
    except ZeroDivisionError: print(name, "zero")
class V:
    def __init__(self, x: float, y: float):
        self.x = x
        self.y = y
    def len(self) -> float: return sqrt(self.x * self.x + self.y * self.y)
    def wrong(self) -> float: return sqrt(self.x * self.y)
    def cross(self, o) -> float: return sqrt(self.x * o.x + self.y * o.y)
def minus(x: float) -> float:
    d = x * x
    d -= 5.0
    return sqrt(d)
def later(x: float) -> float:
    d = x * x
    if x > 3.0: d = -d
    return sqrt(d)
def param(d: float) -> float:
    e = d
    d = d * d
    return sqrt(d) + sqrt(e)
def param2(d: float) -> float:
    r = sqrt(d)
    d = d * d
    return r + sqrt(d)
def grow(v: list[float]) -> float:
    s = 0.0
    for x in v: s += x * x
    return sqrt(s)
def shrink(v: list[float]) -> float:
    s = 0.0
    for x in v: s += x
    return sqrt(s)
def loop(v: list[float]) -> float:
    s = 0.0
    for s in v: pass
    return sqrt(s)
def chain(n: int, x: float) -> float:
    a = x * x
    b = a + 1.0
    for i in range(n):
        c = a * b
        a = b / (c + 1.0)
        b = c + a
    return sqrt(a) + sqrt(b)
def chain2(n: int, x: float) -> float:
    a = x * x
    b = a + 1.0
    for i in range(n):
        c = a - b
        a = b
        b = c
    return sqrt(b)
def walrus(x: float) -> float:
    if (d := x * x * x) != 1.0: pass
    return sqrt(d)
def walrus2(x: float) -> float:
    d = 0.0
    if (d := x * x) != 1.0: pass
    return sqrt(d)
def mod(x: float) -> float: return sqrt(x * x % 7.0) + sqrt(x ** 2) + sqrt(fabs(x)) + sqrt(abs(x)) + sqrt(exp(x)) + sqrt(hypot(x, x))
def cube(x: float) -> float: return sqrt(x ** 3)
def swap(x: float, y: float) -> float:
    a, b = x * x, y
    a, b = b, a
    return sqrt(a)
def div(x: float, y: float) -> float: return sqrt(x * x / (y * y))
def side(v: list[float]) -> float: return sqrt(v.pop() * v.pop())
def index(v: list[float], i: int) -> float: return sqrt(v[i] * v[i] + v[i] * v[i + 1])
def index2(v: list[float], i: int) -> float: return sqrt(v[i] * v[i] + v[i + 1] * v[i + 1])
def closure(x: float) -> float:
    d = x * x
    def neg():
        nonlocal d
        d = -d
    neg()
    return sqrt(d)
def cond(x: float) -> float: return sqrt(x * x if x > 0 else x)
def lits() -> float: return sqrt(2.0) + sqrt(0.0) + sqrt(-0.0)
def ints(n: int, v: list[int]) -> float: return sqrt(len(v)) + sqrt(n)
def gen(x: float):
    d = x * x
    while d > 1.0:
        yield sqrt(d)
        d = d / 2.0 - 1.0
    yield sqrt(d)
for x in [0.0, 1.5, -1.5, 4.0, -4.0, inf, -inf, 1e200, -1e-200]:
    print("x", x)
    show("minus", lambda: minus(x))
    show("later", lambda: later(x))
    show("param", lambda: param(x))
    show("param2", lambda: param2(x))
    show("grow", lambda: grow([x, 2.0, x]))
    show("shrink", lambda: shrink([x, 2.0, x]))
    show("loop", lambda: loop([1.0, x]))
    show("chain", lambda: chain(4, x))
    show("chain2", lambda: chain2(3, x))
    show("walrus", lambda: walrus(x))
    show("walrus2", lambda: walrus2(x))
    if x != inf and x != -inf and x < 1e100: show("mod", lambda: mod(x))
    if abs(x) < 1e100: show("cube", lambda: cube(x))
    show("swap", lambda: swap(2.0, x))
    show("div", lambda: div(2.0, x))
    show("side", lambda: side([x, 3.0]))
    show("index", lambda: index([1.0, x], 0))
    show("index2", lambda: index2([1.0, x], 0))
    show("closure", lambda: closure(x))
    show("cond", lambda: cond(x))
    show("ints", lambda: ints(-3 if x < 0 else 3, [1]))
    if abs(x) < 1e100: show("gen", lambda: list(gen(x))[:4])
    show("V", lambda: V(x, 2.0).len())
    show("V2", lambda: V(x, 2.0).wrong())
    show("V3", lambda: V(x, 2.0).cross(V(1.0, 1.0)))
print(isnan(sqrt(nan)), isnan(minus(nan)), isnan(grow([nan])), lits())
