# s |= t, s &= t, s -= t and s ^= t change the set itself, as in Python
def show(name, *xs): print(name, *[sorted(x) for x in xs])
a = {1, 2, 3}; b = a
b |= {4}; show("or", a, b)
b &= {1, 4, 9}; show("and", a, b)
b -= {1}; show("minus", a, b)
b ^= {4, 5}; show("xor", a, b)
def grow(s, t): s |= t
c = set(); grow(c, {"x"}); show("argument", c)
class Box:
    def __init__(self): self.s = {1}
box = Box(); other = box.s; box.s |= {2}; show("field", other, box.s)
rows = [{1}, {2}]; r = rows[0]; rows[0] |= {3}; show("element", r, rows[0])
d = {"a": {1}}; e = d["a"]; d["a"] |= {7}; show("value", e, d["a"])
s = {1, 2}; s |= s; show("self", s); s -= s; show("self", s)
f = frozenset({1}); g = f; f |= frozenset({2}); show("frozen", f, g)
x = {1: "a"}; y = x; x |= {2: "b"}; print("dict", y, x)
def loop():
    seen = {0}; old = seen
    for i in range(4): seen |= {i, i * 10}
    return old is seen, sorted(old)
print(loop())

def many(n, op):
    a = set(range(0, n, 2)); b = a; c = set(range(0, n, 3))
    if op == 0: b &= c
    elif op == 1: b -= c
    elif op == 2: b ^= c
    else: b |= c
    return a is b, len(a), sum(a)
for n in (0, 1, 7, 100, 5000):
    for op in range(4): print(n, op, many(n, op))
def nested():
    s = {1, 2, 3, 4}
    def cut(k):
        nonlocal s
        s -= {k}
    t = s
    cut(1); cut(3)
    return sorted(s), sorted(t)
print(nested())
z = {1, 2, 3}; w = z
z ^= z; show("xor self", z, w)
z |= {5, 6}; z &= z; show("and self", z, w)
