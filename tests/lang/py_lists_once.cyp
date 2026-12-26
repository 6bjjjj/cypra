def mk(i: int):
    t = [i, 0, i]
    return t
a = [mk(i) for i in range(3)]
print(a, a[0] is a[1])
def mk2(i: int):
    t = [i, 0, i]
    return t
b = list(mk2(i) for i in range(3))
print(b)
def mk3(i: int):
    t = [i, 0, i]
    return t
c = {i: mk3(i) for i in range(3)}
print(c)
def mk4(i: int):
    t = [i, 0, i]
    return t
d = list(map(mk4, range(3)))
print(d)
def mk5(i: int):
    t = [i, 0, i]
    return t
e = [mk5(i + j) for i in range(2) for j in range(2)]
print(e)
def mk6(i: int):
    t = [i, 0, i]
    return t
f = [mk6(i) for i in range(4) if i != 1]
print(f)
def mk7(i: int):
    t = [i, 0, i]
    return t
i = 0
g = []
while i < 3:
    g.append(mk7(i))
    i += 1
print(g)
def mk8(i: int):
    t = [i, 0, i]
    return t
h = sorted(range(3), key=lambda q: mk8(-q)[0])
print(h)
def mk9(i: int):
    t = [i, 0, i]
    return t
k = [x for q in range(3) for x in [mk9(q)]]
print(k)
def mk10(i: int):
    t = [i, 0, i]
    return t
l = [(mk10(q), q) for q in range(3)]
print(l)
def rec(n: int):
    t = [n, n]
    if n > 0:
        u = rec(n - 1)
        u.append(5)
        t[1] = u[0]
    return t
print(rec(3))
def ping(n: int) -> list[int]:
    t = [n, 1]
    return pong(n - 1, t)
def pong(n: int, p: list[int]) -> list[int]:
    if n <= 0: return p
    q = ping(n - 1)
    return [p[0] + q[0], q[1]]
print(ping(6))
def gen():
    for j in range(3):
        z = [j, j * 2]
        yield z
print([v for v in gen()])
m = [[mk11 for mk11 in [q, q]] for q in range(3)]
print(m)
def mk12(i: int):
    t = [i, 0, i]
    return t
n = max([mk12(q) for q in range(4)], key=lambda v: -v[0])
print(n)
def mk13(i: int):
    t = [i, 0, i]
    return t
print(any(mk13(q)[0] > 1 for q in range(3)), all(mk13(q)[1] == 0 for q in range(3)), sum(mk13(q)[2] for q in range(3)))
o = [(lambda z: [z, z])(q) for q in range(3)]
print(o)
def mk14(i: int):
    t = [i, 0, i]
    return t
p = [mk14(1)] * 2 + [mk14(2)]
p[0][0] = 77
print(p)
def mk15(i: int):
    t = [i, 0, i]
    return t
r, s = [mk15(q) for q in range(2)]
r[0] = 5
print(r, s)
def mk16(i: int):
    t = [i, 0, i]
    return t
try:
    u = [mk16(q) for q in range(2)]
finally:
    print("fin")
print(u)
