# Attributes that are first assigned outside of __init__, from outside of the class, on some paths only, or deleted (compared with Python).
class Layer:
    def __init__(self, k): self.k = k
    def forward(self, x):
        self.x = x
        self.n = len(x)
        self.scale = 0.5 * self.k
        self.pair = (self.k, "k")
        return [v * self.k for v in x]
    def backward(self): return sum(self.x) + self.n
    def again(self):
        self.n += 10
        return self.n
l = Layer(2)
print(l.forward([1, 2, 3]), l.backward(), l.scale, l.pair, l.again())
for name in ["x", "n", "scale", "pair"]:
    try:
        m = Layer(1)
        if name == "x": print(m.x)
        if name == "n": print(m.n)
        if name == "scale": print(m.scale)
        if name == "pair": print(m.pair)
    except AttributeError as e:
        print("AttributeError:", e)
try:
    Layer(1).again()
except AttributeError as e:
    print("AttributeError:", e)

class Targets:
    def __init__(self): self.base = 1
    def fill(self):
        self.a, self.b = 1, "two"
        for self.i in range(3):
            pass
        self.total: float = 2
        self.total += 0.5
        return self.a, self.b, self.i, self.total
print(Targets().fill())

# assignments from outside of the class
class Param:
    def __init__(self, v): self.v = v
ps = [Param(1.0), Param(2.0)]
for p in ps:
    p.grad = 0.0
ps[0].grad += 1.5
ps[1].label = "second"
print([p.grad for p in ps], ps[1].label)
try:
    print(ps[0].label)
except AttributeError as e:
    print("AttributeError:", e)
print(hasattr(ps[0], "label"), hasattr(ps[1], "label"), hasattr(ps[0], "v"), hasattr(ps[0], "nothing"))
print(getattr(ps[0], "label", "none"), getattr(ps[1], "label", "none"), getattr(ps[0], "v"), getattr(ps[0], "grad", 0))
setattr(ps[0], "label", "first")
print(ps[0].label)
delattr(ps[0], "label")
print(hasattr(ps[0], "label"))
del ps[1].grad
try:
    print(ps[1].grad)
except AttributeError as e:
    print("AttributeError:", e)
ps[1].grad = 7.0
print(ps[1].grad)

# set on some paths of __init__
class Maybe:
    def __init__(self, x=None):
        if x is not None:
            self.x = x
    def get(self): return self.x if hasattr(self, "x") else -1
print(Maybe(5).get(), Maybe().get(), Maybe(3).x)
try:
    print(Maybe().x)
except AttributeError as e:
    print("AttributeError:", e)

# subclasses
class Base:
    def __init__(self): self.id = 1
    def mark(self): self.seen = True
class Child(Base):
    def __init__(self):
        super().__init__()
        self.extra = [1]
    def note(self): self.text = "child"
objs = [Base(), Child()]
objs[1].mark()
for o in objs:
    print(type(o).__name__, hasattr(o, "seen"), getattr(o, "seen", False))
c = Child()
c.note()
print(c.text, hasattr(c, "seen"))
try:
    print(objs[0].seen)
except AttributeError as e:
    print("AttributeError:", e)

# a method that nobody calls
class Unused:
    def __init__(self): self.a = 1
    def never(self): self.b = [1, 2]
u = Unused()
print(u.a, hasattr(u, "b"))

class Tree:
    def __init__(self, v): self.v = v
    def attach(self, other): self.parent = other
t1, t2 = Tree(1), Tree(2)
t2.attach(t1)
print(t2.parent.v, hasattr(t1, "parent"))
try:
    print(t1.parent.v)
except AttributeError as e:
    print("AttributeError:", e)

# names assigned through a class are class attributes, not fields that objects may lack
class Account:
    count = 0
    def __init__(self, owner):
        self.owner = owner
        Account.count += 1
    def show(self): return f"{self.owner} {self.count}"
class Config:
    _instance = None
    def __init__(self): self.values = {}
    @classmethod
    def get(cls):
        if cls._instance is None:
            cls._instance = cls()
        return cls._instance
a = Account("a")
b = Account("b")
print(a.show(), b.show(), Account.count)
Config.get().values["k"] = 1
print(Config.get().values, hasattr(a, "_instance"))
p = Account("p")
p.note = "x"
print(p.note, hasattr(a, "note"))
