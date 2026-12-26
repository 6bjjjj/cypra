# A field that a method assigns is a part of a key while it is still missing: the look-ahead (compiler/src/cgen/quiet.rs) must not hash it. The first variant has a value.
N = 100000
enum Shape:
    Round(r: int)
    Named(name: str, inner: Shape?)
class Walk:
    def __init__(self):
        self.d: dict[(Shape, int), int] = {}
        self.order = [i * 7919 % N for i in range(N)]
    def prepare(self, s: Shape): self.shape = s
    def run(self, use: int) -> int:
        t = 0
        k = 0
        for i in self.order:
            k += 1
            t += i
            if k >= use: t += self.d.get((self.shape, i), -1)
        return t
w = Walk()
g = Shape.Named("abc", Shape.Round(3))
for i in range(N): w.d[(g, i)] = i
print(w.run(10000000))
try: print(w.run(50000))
except AttributeError as e: print("AttributeError", e)
w.prepare(g)
print(w.run(10))
