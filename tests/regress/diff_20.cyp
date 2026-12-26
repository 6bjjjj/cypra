# An override with a default value of its own, called through the base class.
class A:
    def m(self, k: int = 1) -> int: return k * 2
class B(A):
    def m(self, k: int = 10) -> int: return k
class C(A):
    def m(self, k: int = 20) -> int: return k
xs: list[A] = [A(), B(), C()]
print(xs[0].m(), xs[1].m(), xs[2].m())
