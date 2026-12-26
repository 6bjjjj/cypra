# several names on one line: the value is calculated once, and all of them have the same object
calls: list[str] = []
def say(s: str, v: int) -> int:
    calls.append(s)
    return v
def half(v: int) -> float:
    calls.append("half")
    return v / 2
class Box:
    def __init__(self): self.xs = [0, 0, 0]
def local():
    a = b = c = say("local", 3)
    x = y = half(5)
    xs = ys = [1, 2]
    xs.append(3)
    d = e = {"k": 1}
    d["l"] = 2
    p = q = Box()
    p.xs[1] = 7
    p.xs[0] = q.xs[2] = z = say("mixed", 9)
    (m, n) = o = (say("m", 1), say("n", 2))
    return a, b, c, x, y, xs, ys, xs is ys, e, q.xs, z, m, n, o
print(local())
a = b = say("module", 4)
u = v = half(3)
xs = ys = [say("item", 1)]
ys.append(5)
print(a, b, u, v, xs, xs is ys)
for i in range(2):
    k = l = half(i)
    s = t = f"{say('text', i)}"
    print(k, l, s, t)
def nothing():
    f = g = 0.0
    f += 1.5
    return f, g
print(nothing())
print(calls)
