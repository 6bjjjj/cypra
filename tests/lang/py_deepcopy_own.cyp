# deepcopy() calls the __deepcopy__ of objects wherever they lie in what it copies.
import copy
from typing import Optional
class Shared:
    def __init__(self, n: int) -> None: self.n = n
    def __deepcopy__(self, memo: dict[int, object]) -> "Shared":
        print("own copy", self.n)
        return self
class Holder:
    def __init__(self, part: Shared, name: str) -> None:
        self.part = part
        self.names = [name]
        self.up: Optional[Holder] = None
class Next:
    def __init__(self, n): self.n = n
    def __deepcopy__(self, memo):
        if self.n == 99: raise RuntimeError("no copy")
        return Next(self.n + 1)
class Under(Next): pass
s = Shared(1)
t = copy.deepcopy([s, s])
print(t[0] is s, t[1] is s, copy.deepcopy(s) is s)
h = Holder(s, "a"); h.up = h
k = copy.deepcopy(h)
print(k is h, k.part is s, k.up is k, k.names, k.names is h.names)
a, b = Next(1), Under(5)
c = copy.deepcopy({"x": [a, b, a], "y": [b]})
print([i.n for i in c["x"]], c["x"][0] is c["x"][2], c["x"][1] is c["y"][0], copy.deepcopy((a, 2, "z"))[0].n)
try: copy.deepcopy([Next(3), Next(99), Next(4)])
except RuntimeError as e: print(e)
many = copy.deepcopy([[Next(i), Next(i)] for i in range(100, 3100)])
print(sum(p[0].n + p[1].n for p in many), copy.deepcopy([[1], [2]]), copy.copy([a])[0] is a)
class Small:
    def __init__(self, n): self.n = n
    def __deepcopy__(self, memo): return Small(self.n + 1000)
class Pair:
    def __init__(self, a, b): self.a, self.b = a, b
p = copy.deepcopy([Pair(Small(1), [Small(2)]), Pair(Small(3), [])])
print([q.a.n for q in p], p[0].b[0].n, copy.deepcopy(Small(4)).n)
