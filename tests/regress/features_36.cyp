# The default of the override is used, not the one of the static type.
class A:
    def g(self, x: int, y: int = 1) -> int: return x * 10 + y
class B(A):
    def g(self, x: int, y: int = 2) -> int: return x * 10 + y
a: A = B()
print(a.g(1))
