# EXPECTED: Python prints 2 1 / {'b', ...}: 7 is what __hash__ returned. ACTUAL: hash(x) is another number.
# Harmless, except for a class whose __hash__ is used directly: hash(a) == a.__hash__() is False.
class A:
    v: int
    def __hash__(self) -> int: return self.v
a = A(7)
print(hash(a), a.__hash__(), hash(a) == a.__hash__())
