# callable(x) decides while compiling, and narrows an optional function
class Writer:
    out: list[str] = []
    def write(self, s: str): self.out.append(s)
def stream(parts) -> list[str]:
    w = Writer()
    if callable(parts): parts(w)
    else:
        for p in parts: w.write(p)
    return w.out
def gen():
    yield "a"
    yield "b"
def f(out):
    out.write("x")
    out.write("y")
def g(out: Writer): out.write("z")
print(stream(gen()), stream(["1", "2"]), stream(f), stream(g), stream(lambda o: o.write("l")))
class Obj:
    def go(self, w: Writer): w.write("obj")
print(stream(Obj().go))
def opt(f: (fn() -> int)? = None) -> int: return f() if callable(f) else -1
class K:
    def __call__(self) -> int: return 5
print(callable(len), callable(3), callable(g), callable(Obj), callable("a"), callable(K()), callable(Obj()), opt(), opt(lambda: 4))
