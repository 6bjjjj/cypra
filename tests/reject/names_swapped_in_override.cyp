# error: 'a' is given by name, and in Y.f() this parameter has another place
class Base:
    def f(self, a, b): return f"base a={a} b={b}"
class Y(Base):
    def f(self, b, a): return f"a={a} b={b}"
for o in [Base(), Y()]: print(o.f(a=1, b=2))
