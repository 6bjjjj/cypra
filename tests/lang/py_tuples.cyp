words = ["listen", "silent", "enlist", "abc", "cab", "x"]
groups = {}
for w in words:
    key = tuple(sorted(w))
    groups.setdefault(key, []).append(w)
for k, v in groups.items():
    print(k, v)
t = tuple(range(5))
print(t, len(t), t[0], t[-1], t[1:3], t[::-1], 3 in t, sum(t), max(t))
print(tuple([1, "a", 2.5]), tuple("abc"), tuple(), tuple(x * x for x in range(1)))
print(t == (0, 1, 2, 3, 4), t < (0, 2), t + (9,), (7,) + t, t * 2)
result = ()
for i in range(4):
    result += (i * i,)
print(result)
rows = [[1, 2, 3], [4, 5, 6]]
print(list(zip(*rows)))
for col in zip(*rows):
    print(col, sum(col))
seen = set()
state = [1, 2, 3]
for _ in range(5):
    s = tuple(state)
    if s in seen:
        print("again", s)
        break
    seen.add(s)
    state = state[1:] + state[:1]
a, b, *c = tuple(range(6))
print(a, b, c)
def norm(v: tuple[int, ...]) -> int:
    return sum(x * x for x in v)
print(norm((1, 2, 3)), norm(tuple(state)))
print(isinstance(t, tuple), isinstance([1], tuple))
pts = [(1, 2), (3, 4)]
print(tuple(pts), dict([(tuple([1, 2]), "a")]))
x = (1, *[2, 3], 4)
print(x, (*pts[0], 5))
def f(*args):
    print(args, len(args))
    return args
f(1, 2, 3); f("a"); f()
print(sorted([(3, 1), (1, 2), (1, 1)]), min([(2, "b"), (1, "z")]))
matrix = [[1, 2], [3, 4], [5, 6]]
t2 = tuple(tuple(r) for r in matrix)
print(t2, t2[1][0], hash(t2) == hash(tuple(tuple(r) for r in matrix)))
print(",".join(tuple("abc")), t.index(3), t.count(1))
for i, (p, q) in enumerate(zip(t, "abcde")):
    print(i, p, q, end="|")
print()
print(*t, sep="-")
