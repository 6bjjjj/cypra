# What the body of a named tuple assigns without a type belongs to the class and is no element of the tuple
from typing import NamedTuple, ClassVar
from dataclasses import dataclass


class A(NamedTuple):
    x: int
    y: int = 2
    names = ["x", "y"]
    LIMIT = 10

    def ok(self):
        return self.x < self.LIMIT and self.y in (1, 2) and len(self.names) == 2


@dataclass
class B:
    x: int
    count: ClassVar[int] = 0
    size = 5


a = A(1)
print(a, a.ok(), A.LIMIT, A.names, hash(a) == hash(A(1, 2)), a == A(1, 2), a < A(1, 3), a._replace(x=20).ok(), a._asdict())
x, y = a
print(x, y, len(a), a[1], {a: 1}[A(1, 2)])
B.count += 1
b = B(3)
print(b, b.size, B.size, B.count, b.count)
print(sorted([A(3), A(1, 9), A(1)]))
print(A._fields, len(A(1)), *A(4, 5))
