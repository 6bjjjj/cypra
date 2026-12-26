# Functions that run without a visible call read what the loop sets: keys of sort(), operators and special methods of a class, map() and filter(). With --cores, too.
from functools import cmp_to_key
def work(n: int) -> int:
    t = n
    for k in range(20000): t = (t * 31 + k) % 1009
    return t
N = 60
a = 1
out: list[str] = []
for i in range(N):
    a = i % 5 + 1
    xs = [5, 3, 8, 1]
    xs.sort(key=lambda q: q * a % 7)
    out.append(f"{xs} {work(i) * 0}")
print("sort", out == [f"{sorted([5, 3, 8, 1], key=lambda q: q * (k % 5 + 1) % 7)} 0" for k in range(N)])
b = 0
class P:
    def __init__(self, v: int): self.v = v
    def __eq__(self, o) -> bool: return (self.v + b + work(1) * 0) % 3 == o.v % 3
    def __lt__(self, o) -> bool: return (self.v + b) % 5 < (o.v + b) % 5
    def __hash__(self) -> int: return 1
    def __len__(self) -> int: return b
    def __contains__(self, q: int) -> bool: return q == b
    def __getitem__(self, q: int) -> int: return q + b
    def __add__(self, o) -> int: return self.v + o.v + b
    def __call__(self) -> int: return b * 2
    def __bool__(self) -> bool: return b % 2 == 1
    def __iter__(self): yield b
    def __enter__(self): return b
    def __exit__(self, *e): pass
def test(name: str, f):
    print(name, f())
res: list[str] = []
for i in range(N):
    b = i
    w = work(i) * 0
    p = P(1)
    parts = [str(P(1) == P(2)), str(P(1) != P(2)), str(P(1) < P(4)), str(P(2) in [P(0), P(1)]), str(len(p)), str(i in p), str(p[3]), str(p + p), str(p()), str(bool(p)), str([q for q in p]), str(min([P(1), P(3), P(4)]).v)]
    with p as c: parts.append(str(c))
    res.append(" ".join(parts) + f" {w}")
want: list[str] = []
for i in range(N):
    m = min([1, 3, 4], key=lambda q: (q + i) % 5)
    want.append(f"{(1 + i) % 3 == 2} {(1 + i) % 3 != 2} {(1 + i) % 5 < (4 + i) % 5} {(2 + i) % 3 == 0 or (2 + i) % 3 == 1} {i} True {3 + i} {2 + i} {2 * i} {i % 2 == 1} [{i}] {m} {i} 0")
bad = [k for k in range(N) if res[k] != want[k]]
print("operators", len(bad), res[bad[0]] if bad else "", want[bad[0]] if bad else "")
c = 1
out = []
for i in range(N):
    c = 1 if i % 2 else -1
    out.append(f"{sorted([5, 3, 8, 1], key=cmp_to_key(lambda p, q: (p - q) * c))} {work(i) * 0}")
print("compare", out == [f"{sorted([5, 3, 8, 1], reverse=k % 2 == 0)} 0" for k in range(N)])
d = 2
out = []
for i in range(N):
    d = i
    out.append(f"{list(map(lambda q: q + d, [1, 2]))} {list(filter(lambda q: q > d, [10, 30, 50]))} {work(i) * 0}")
print("map", out == [f"{[1 + k, 2 + k]} {[q for q in [10, 30, 50] if q > k]} 0" for k in range(N)])
