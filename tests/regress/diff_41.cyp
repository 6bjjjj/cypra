# expected (Python): 9 / 0 1 / True   -- actual: all rejected
# method values of builtin types (d.get, xs.append, str.lower), unpacking a generator, `in` on a generator
d = {"x": 5, "y": 9}
print(d[max(d, key=d.get)], sorted(["b", "A"], key=str.lower))
def g(n):
    for i in range(n): yield i
a, b = g(2)
print(a, b)
print(3 in g(9))
