# type(a) is type(b) asks for the type, also when its name is long
class Version:
    def __init__(self, v): self.v = v
    def __eq__(self, o): return type(self) is type(o) and self.v == o.v
class VersionNumbersOfPrograms(Version): pass
a, b, c = Version(1), Version(1), VersionNumbersOfPrograms(1)
print(a == b, a == c, type(a) is type(b), type(a) is not type(b), type(a) is type(c), type(a) is Version)
xs = [a, c, b]
print([type(x) is type(xs[0]) for x in xs], [type(x) is not type(xs[1]) for x in xs])
t = type(xs[1])
print(t is type(c), t is type(a), type(1) is type(2), type("a") is type("b"), type([1]) is type([2]), type(1) is not type("a"))
