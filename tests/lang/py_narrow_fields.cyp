# A field that is stored from an optional parameter after the test for None has the type without None
class A:
    def __init__(self, x: int | None = None, names: list[str] | None = None):
        if x is None: x = 5
        self.x = x
        self.names = names if names is not None else []
a = A()
print(a.x + 1, len(a.names), A(7).x * 2, A(1, ["p"]).names[0].upper())
class B:
    def __init__(self, x: int | None):
        if x is not None: self.y = x + 1
        else: self.y = 0
        self.raw = x
b = B(3)
print(b.y + 1, b.raw is None, B(None).raw)
class C:
    def __init__(self, parent: "C | None" = None):
        self.parent = parent
        self.depth = 0 if parent is None else parent.depth + 1
print(C(C(C())).depth, C().parent is None)

# len() of a tuple decides which branch there is
def last(v):
    if len(v) == 4: return v[3]
    elif len(v) >= 2: return v[1]
    else: return v[0]
print(last((1, 2, 3)), last((1, 2, 3, 4)), last(("a",)))
def kind(p):
    if len(p) > 2 and p[2] > 0: return "3d"
    return "2d" if 2 == len(p) else "flat 3d"
print(kind((1, 2)), kind((1, 2, 3)), kind((1, 2, 0)))
def add(*args):
    if len(args) == 2: return args[0] + args[1]
    return 0
print(add(1, 2), add(5))
