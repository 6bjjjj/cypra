# Small classes whose objects never change are kept like structs (src/values.rs), and nobody may notice it. A method of such an object goes on with
# its own object, also when the place where the object was gets another one while the method runs: `ps[0].f(ps)` where f() assigns to ps[0].
class P:
    def __init__(self, x: int, name: str):
        self.x = x
        self.name = name
    def __repr__(self) -> str: return f"P({self.x}, {self.name})"
    def replace_in(self, ps: list["P"]) -> str:
        ps[0] = P(self.x + 100, "new one in the list")
        return f"{self.x} {self.name}"
    def grow(self, ps: list["P"]) -> str:
        for i in range(50): ps.append(P(i, "filler " * 3))
        return f"{self.x} {self.name}"
    def clear(self, ps: list["P"]) -> str:
        ps.clear()
        for i in range(20): ps.append(P(-i, "other " * 4))
        return f"{self.x} {self.name}"
    def in_dict(self, d: dict[str, "P"]) -> str:
        for i in range(60): d[f"k{i}"] = P(i, "of the dict " * 2)
        d["a"] = P(7, "seven")
        return f"{self.x} {self.name}"
    def in_holder(self, h: "Holder") -> str:
        h.p = P(-1, "put into the holder")
        return f"{self.x} {self.name}"
    def in_global(self) -> str:
        global g
        g = P(-2, "the new global")
        return f"{self.x} {self.name}"
    def call(self, f) -> str:
        f()
        return f"{self.x} {self.name}"
    def plus(self, o: "P") -> "P": return P(self.x + o.x, self.name + o.name)

class Step: # a method that assigns to `self` changes nothing outside of it
    def __init__(self, n: int, name: str):
        self.n = n
        self.name = name
    def next(self) -> "Step": return Step(self.n + 1, self.name + "+")
    def climb(self, k: int) -> str:
        while k > 0:
            self = self.next()
            k -= 1
        return f"{self.n} {self.name}"

class Two:
    def __init__(self, p: P, q: P):
        self.p = p
        self.q = q

class Holder:
    def __init__(self, p: P):
        self.p = p
        self.log: list[str] = []
    def show(self) -> str: return self.p.in_holder(self) + f" / {self.p}"

g = P(1, "the first global")

def first_then(p: P, n: int) -> str: return f"{p} {n}"
def change(ps: list[P]) -> int:
    ps[0] = P(55, "changed while arguments were read")
    return len(ps)
def loops():
    ps = [P(i, f"name {i} of the list") for i in range(4)]
    for p in ps:
        ps[p.x] = P(p.x * 10, "x")
        print(p, end="; ")
    print(ps)
    for p in ps:
        if len(ps) < 9: ps.append(p.plus(p))
        print(p.x, end=" ")
    print()
    for i, p in enumerate(ps):
        ps[i], ps[0] = ps[0], ps[i]
        print(p, end=" ")
    print()
    d = {"a": P(1, "one"), "b": P(2, "two")}
    for k, v in d.items():
        d[k] = P(v.x + 5, "later")
        print(k, v, d[k])
def closures():
    p = P(3, "in a closure")
    def swap():
        nonlocal p
        p = P(4, "replaced by the closure")
    print(p.call(swap), p)
def handler():
    p = P(1, "before")
    try:
        p = P(2, "inside of try")
        if p.x == 2: raise ValueError("x")
    except ValueError:
        print(p)

ps = [P(1, "one of the list"), P(2, "two of the list")]
print(ps[0].replace_in(ps), ps)
ps = [P(1, "one of the list"), P(2, "two of the list")]
print(ps[1].grow(ps), len(ps), ps[0].grow(ps))
print(ps[1].clear(ps), ps[:2])
d = {"a": P(5, "five of the dict")}
print(d["a"].in_dict(d), d["a"])
h = Holder(P(8, "eight of the holder"))
print(h.p.in_holder(h), h.p)
print(h.show())
print(g.in_global(), g)
ps = [P(1, "one of the list"), P(2, "two of the list")]
print(first_then(ps[0], change(ps)), ps[0])
a = ps[0]
ps[0] = P(9, "nine")
print(a, ps[0])
ps[0], ps[1] = ps[1], ps[0]
print(ps)
ps[0], ps[1] = ps[1].plus(ps[0]), ps[0]
print(ps)
loops()
closures()
handler()
def parts():
    s = Step(1, "a step")
    print(s.climb(3), s.n, s.name)
    steps = [s, s]
    print(steps[0].climb(2), steps[0].n, steps[1].name)
    t = Two(P(1, "left of two"), P(2, "right of two"))
    print(t.p.plus(t.q), t.p.in_holder(Holder(t.p)), t.p)
    p = P(5, "before the assignment")
    print(p.plus((p := P(6, "in the arguments"))), p)
    for q in [t.p, t.q]: print(q.plus(q).plus(t.p))
parts()
