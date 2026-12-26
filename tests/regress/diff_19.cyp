# expected (Python): 7 / 7 107 / ['b', 'c']
# actual: C compiler error "passing argument 1 of 'fn..' from incompatible pointer type" (method value of an inherited method)
class A:
    def m(self, k: int) -> int: return k + 2
    def n(self) -> str: return "a"
class B(A):
    def n(self) -> str: return "b"
class C(B):
    def m(self, k: int) -> int: return k + 102
    def n(self) -> str: return "c"
f = B().m
print(f(5))
xs: list[A] = [B(), C()]
g, h = xs[0].m, xs[1].m
print(g(5), h(5))
b: A = B()
c: A = C()
p = b.n
q = c.n
print([p(), q()])
