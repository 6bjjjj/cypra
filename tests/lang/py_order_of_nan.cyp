# Tuples and lists are ordered by the first elements that are not equal, also when one of them is nan; a set or dict display evaluates all elements before it asks for a hash.
from dataclasses import dataclass
nan = float("nan")
def four(a, b): return [a < b, a <= b, a > b, a >= b, a == b, a != b]
print(four([1.0, 2.0], [1.0, 2.0]), four([1.0], [1.0, 2.0]), four([], [1.0]), four([1, 2], [1, 3]), four([2.0, nan], [1.0, nan]))
print(four((1, "a", 2.0), (1, "a", 3.0)), four((1, "a", nan), (1, "b", nan)), four((nan,), (1.0,)), four(((1.0, nan), 1), ((1.0, 2.0), 0)))
print(four([(1, nan)], [(1, 2.0)]), four([[nan], [1.0]], [[2.0], [1.0]]), four([(1, 2.0)], [(1, 2.0)]), four((), ()), four(["a", "b"], ["a", "c"]), four("a", "b"))
@dataclass(order=True)
class P:
    x: float
    y: int
print(four(P(nan, 1), P(1.0, 1)), four(P(1.0, 1), P(1.0, 2)), four(P(1.0, 2), P(1.0, 2)))
class K:
    def __init__(self, a, b): self.a, self.b = a, b
    def __eq__(self, o): return self.a == o.a
    def __lt__(self, o): return self.b < o.b
    def __repr__(self): return f"K{self.a}{self.b}"
print([K(1, 2), K(1, 1)] < [K(1, 1), K(2, 5)], [K(1, 5)] < [K(1, 9)], sorted([[K(1, 9), K(2, 2)], [K(1, 1), K(3, 1)]]), sorted([[2, 1], [1, 5], [1]]), sorted([("b", 1.5), ("a", 2.0)]))
print(sorted([[1.0, 3.0], [1.0, 2.0], [0.5]]), max([1.5, 2.5], [1.5, 3.5]), min((1, 2.0), (1, 1.0)))
class H:
    def __init__(self, k): self.k = k; log.append(f"new{k}")
    def __hash__(self): log.append(f"hash{self.k}"); return self.k
    def __eq__(self, o): log.append(f"eq{self.k}{o.k}"); return self.k == o.k
log = []
def v(n): log.append(f"v{n}"); return n
s = {H(1), H(2), H(1)}; print(len(s), log); log.clear()
d = {H(1): v(1), H(2): v(2), H(1): v(3)}; print(len(d), list(d.values()), log); log.clear()
e = {(H(1), 1): v(1), (H(2), 1): v(2)}; print(len(e), log); f = {v(1): H(5), v(2): H(6)}; print(len(f), log)
for a, b in ((1, 0), (0, 0)):
    for k in range(4):
        try:
            if k == 0: print(a % b == 0)
            elif k == 1: print(a // b)
            elif k == 2: print(a / b)
            else: print(a % b)
        except ZeroDivisionError as z: print(z)
