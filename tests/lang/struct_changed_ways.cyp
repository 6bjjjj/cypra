struct S:
    n: int = 0
    def put(self, v: int): self.n = v
    def __setitem__(self, i: int, v: int): self.n = v
    def __call__(self, v: int): self.n = v
struct W:
    s: S = S()
    t: (S, S) = (S(), S())
    o: S? = S()
    u: S = S()
    @property
    def inner(self) -> S: return self.s
    def a(self, v: int): self.t[-1].put(v)
    def b(self, v: int):
        if self.o is not None: self.o.put(v)
    def c(self, v: int): self.s.n = v
    def d(self, v: int): W.c(self, v)
    def e(self, v: int): self.t[0][0] = v
    def f(self, v: int): self.s(v)
    def g(self, v: int): (self.u if v > 3 else self.s).put(v)
    def h(self, v: int): self.inner.put(v)
class B:
    def __init__(self): self.w = W()
    @property
    def p(self) -> W: return self.w
def main():
    x = W()   # in a variable all of them arrive
    x.a(1); x.b(2); x.d(3); x.e(4); print(x.t[1].n, x.o!.n, x.s.n, x.t[0].n)
    x.f(5); print(x.s.n); x.g(6); print(x.u.n); x.h(7); print(x.s.n)
    y = B()   # behind a property they are lost
    y.p.a(1); y.p.b(2); y.p.d(3); y.p.e(4); print(y.w.t[1].n, y.w.o!.n, y.w.s.n, y.w.t[0].n)
    y.p.f(5); print(y.w.s.n); y.p.g(6); print(y.w.u.n); y.p.h(7); print(y.w.s.n)
main()
