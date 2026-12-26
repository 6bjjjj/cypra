class A:
    def m(self, k: int) -> int: return k + 2
    def n(self) -> str: return "a"
class C(A):
    def m(self, k: int) -> int: return k + 102
    def n(self) -> str: return "c"
xs: list[A] = [A(), C()]
g = xs[0].m
h = xs[1].m
print(g(5), h(5))
c: A = C()
q = c.n
print(q(), [z() for z in [x.n for x in xs]], list(map(xs[1].m, [1, 2])))
def ap(f): return f()
print(ap(c.n), ap(xs[1].n), sorted([3, 1], key=c.m))
