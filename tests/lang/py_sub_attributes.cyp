# Static and class methods, class attributes, properties in place of fields, hasattr, getattr and callable follow the class of the object, not the type of the variable.
from typing import Callable, Optional

class Base:
    kind = "base"
    size = 1
    limits = [1, 2]
    def __init__(self) -> None: self.k = 2
    @staticmethod
    def unit() -> str: return "base"
    @staticmethod
    def scale(x: int, by: int = 2) -> int: return x * by
    @classmethod
    def label(cls) -> str: return "L" + cls.__name__
    @classmethod
    def make(cls) -> "Base": return cls()
    def show(self) -> str: return f"{self.unit()} {self.label()} {self.scale(3)} {self.scale(by=5, x=1)} {self.kind} {self.size} {self.k}"
    def of_class(self) -> str: return f"{type(self).kind} {self.__class__.size} {type(self).__name__} {type(self).unit()}"
class Sub(Base):
    kind = "sub"
    @staticmethod
    def unit() -> str: return "sub"
    @staticmethod
    def scale(x: int, by: int = 10) -> int: return x * by + 1
class Low(Sub):
    limits = [9]
    size = 5
    @classmethod
    def label(cls) -> str: return "low " + super().label()
    def above(self) -> str: return f"{super().kind} {self.kind} {super().limits} {self.limits} {super().size} {self.size}"
class Other(Base):
    kind = "other"
    @property
    def size(self) -> int: return self.k * 10
all_kinds: list[Base] = [Base(), Sub(), Low(), Other()]
for x in all_kinds:
    print(x.show(), "|", x.unit(), x.label(), x.scale(1), x.scale(1, 4), type(x.make()).__name__, x.size, x.kind, x.limits)
print([x.of_class() for x in all_kinds[:3]], type(all_kinds[3]).kind, Low().above())
o = Other()
o.k = 7
all_kinds[3].k = 5
print(o.size, all_kinds[3].size, all_kinds[3].show(), Base.size, Low.size, [f() for f in [x.unit for x in all_kinds]])
all_kinds[0].size = 8
all_kinds[1].size += 1
print([x.size for x in all_kinds])
try: all_kinds[3].size = 3
except AttributeError as e: print("AttributeError", e)

# an attribute of the object hides that of the class, but type(x) asks the class
class Limit:
    limit = 10
    def __init__(self, n: int) -> None:
        if n: self.limit = n
    def show(self) -> str: return f"{type(self).limit} {self.__class__.limit} {self.limit}"
class Wide(Limit):
    limit = 99
print(Limit(0).show(), "|", Limit(5).show(), "|", Wide(0).show(), "|", Wide(7).show())

# a property with a setter in the subclass
class Plain:
    def __init__(self) -> None: self.level = 1
class Loud(Plain):
    def __init__(self) -> None:
        self.raw = 0
        super().__init__()
    @property
    def level(self) -> int: return self.raw
    @level.setter
    def level(self, v: int) -> None: self.raw = v * 2
def turn(p: Plain, v: int) -> int:
    p.level = v
    p.level += 1
    return p.level
print(Loud().level, turn(Plain(), 5), turn(Loud(), 5))

# what only subclasses have
class Thing:
    def __init__(self) -> None: self.n = 1
class Tool(Thing):
    tag = "tool"
    def __init__(self) -> None:
        super().__init__()
        self.extra = 5
    def run(self, times: int) -> int: return self.n + self.extra * times
    def __call__(self) -> int: return 7
class Prop(Thing):
    @property
    def extra(self) -> int: return 9
class Named(Thing):
    def run(self, times: int) -> int: return -times
    def name_it(self) -> None: self.title = "titled"
def look(b: Thing) -> str: return f"{hasattr(b, 'run')} {hasattr(b, 'extra')} {getattr(b, 'extra', -1)} {getattr(b, 'tag', '-')} {callable(b)} {hasattr(b, 'title')}"
def use(b: Thing) -> str:
    out = ""
    if hasattr(b, "run"): out += f"run {b.run(2)} "
    if hasattr(b, "extra") and b.extra > 5: out += f"extra {b.extra} "
    if callable(b): out += f"call {b()} "
    if not hasattr(b, "tag"): return out + "no tag"
    return out + b.tag
named = Named()
for b in [Thing(), Tool(), Prop(), named]: print(look(b), "|", use(b))
named.name_it()
print(look(named), getattr(named, "title", "none"))
def calls(b: Optional[Thing]) -> str: return "yes" if callable(b) else "no"
print(calls(None), calls(Tool()), calls(Prop()))

# super().__init__() of a class without a constructor does nothing
class Sizes:
    size = 5
    name = "base"
class Small(Sizes):
    def __init__(self, n: int) -> None:
        self.size = n
        super().__init__()
        self.extra = self.size + 1
class Tiny(Small):
    name = "tiny"
print(Small(9).size, Small(9).extra, Small(9).name, Tiny(2).size, Tiny(2).name)

# the default of getattr is an argument like any other
seen: list[int] = []
def fresh() -> str:
    seen.append(len(seen))
    return f"none{len(seen)}"
class Label:
    def __init__(self, v: int) -> None: self.v = v
    def tag(self, t: str) -> None: self.label = t
def pick(n: Label) -> str:
    n.label = "picked"
    return "default"
a, b2 = Label(1), Label(2)
a.tag("A")
print(getattr(a, "label", fresh()), getattr(b2, "label", fresh()), getattr(a, "v", len(fresh())), seen)
print(getattr(b2, "label", pick(b2)), b2.label)

# an attribute in place of a property of the base class
class Sheet:
    name = "sheet"
    def __init__(self, v: int) -> None: self.v = v
    @property
    def twice(self) -> int: return self.v * 2
    @property
    def title(self) -> str: return f"{self.name}{self.twice}"
class Page(Sheet):
    twice = 7
    @property
    def name(self) -> str: return "page" + str(self.v)
sheets: list[Sheet] = [Sheet(1), Page(1)]
print([x.title for x in sheets], [x.twice for x in sheets], Page(5).title, Page(5).twice)
