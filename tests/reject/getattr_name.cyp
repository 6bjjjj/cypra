# error: the name in getattr() must be a literal
class A:
    x: int = 1
a = A()
for n in ["x"]: print(getattr(a, n))
