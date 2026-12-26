# The same at the top level of a program, where variables are global, and with functions that share variables
total = 0
count = 0
calls = 0
out = []
def f(x):
    n = 0
    for k in range(25): n += (x * k + 7) % 11
    return n
def counted(x):
    global calls
    calls += 1
    return f(x)
def with_total(x): return f(x) + total
for i in range(100):
    v = f(i)
    total += v
    if v % 2:
        count += 1
        out.append(v)
print(total, count, out, i, v)
for i in range(20): total += with_total(i)
print(total)
for x in out[:20]: total += counted(x)
print(total, calls, x)
grid = [[f(x + y) for x in range(5)] for y in range(6)]
for row in grid:
    for k in range(5): row[k] += total % 7
print(grid)
best = None
for n, row in enumerate(grid):
    s = sum(f(x) for x in row)
    if best is None or s > best: best = s
print(best, n)
def outer(n):
    seen = 0
    names = []
    def note(x):
        nonlocal seen
        seen += 1
        return f(x)
    def twice(x): return note(x) + f(n)
    a = [note(i) for i in range(n)]
    b = [twice(i) for i in range(n)]
    for i in range(n):
        def named(): return f"{i}:{f(i)}"
        names.append(named())
    return a, b, seen, names
print(outer(12))
def make(n):
    fs = []
    for i in range(n):
        k = f(i)
        fs.append(lambda x: x + k)
    return [g(1) for g in fs]
print(make(9))
def squares(n):
    for i in range(n): yield f(i) ** 2
print(sum(squares(30)), [x for x in squares(5)])
class Tree:
    def __init__(self, v, kids):
        self.v = v
        self.kids = kids
    def total(self): return self.v + sum(k.total() for k in self.kids)
    def grow(self, by):
        self.v += by
        for k in self.kids: k.grow(by + 1)
def build(depth, v): return Tree(v, [build(depth - 1, v * 3 + i) for i in range(3)] if depth else [])
t = build(5, 1)
t.grow(2)
print(t.total(), build(3, 2).total())
names = {}
for w in "the quick brown fox jumps over the lazy dog and the quick cat".split():
    names.setdefault(w[0], []).append(w)
print(names)
data = [3, 1, 2]
for x in data:
    if len(data) < 10: data.append(x + f(x))
print(data)
a = b = 0
for i in range(50): a, b = b, a + f(i)
print(a, b)
