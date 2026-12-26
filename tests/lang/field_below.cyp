# A field that a derived class declares and the program assigns from outside belongs to that class, not to its base
class Base:
    a: int
class Middle(Base):
    f: int
class Low(Middle):
    g: str = "g"
y = [Middle(1, 2)][0]
y.f = 6
z = Low(3, 4)
z.g = "other"
z.f += 1
print(y.f, y.a, z.a, z.f, z.g)
b: Base = z
print(b.a)
# joining a task that no code starts
class Holder:
    t: Task[int]? = None
def end(h: Holder):
    if (t := h.t) is not None: print(t.join(), t.done())
end(Holder())
# a type of another module under its other name
from alias_types.kinds import Whole
from alias_types import kinds
print(Whole(1).x + kinds.Whole(2).x, kinds.Both(5, "s").b)
