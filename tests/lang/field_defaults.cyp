# The default of a field is evaluated in the file of the class that declares it, also when the base class comes from another one.
from fields_base.base import Base
LIMIT = 3
def seven() -> int: return 7
class Child(Base):
    a: int = LIMIT
    b: int = seven()
class Grandchild(Child):
    y: int = LIMIT + 1
    c: str = "c" * LIMIT
c = Child()
print(c.x, c.y, c.a, c.b)
g = Grandchild(b=1)
print(g.x, g.y, g.a, g.b, g.c)
print(Child(1, 2).a, Base().y)
