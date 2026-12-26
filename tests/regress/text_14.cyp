# expected (Python): b b 2 10
# happens:  a a 1 5. As soon as the parent class has an __init__, the value that a subclass gives to a class attribute is ignored on its
#           objects (B.kind is "b", B().kind is "a"). Without any __init__ it is right. No error, just the wrong value.
class A:
    kind = "a"
    factor = 1
    def __init__(self, n: int): self.x = n * self.factor
    def show(self): return self.kind
class B(A):
    kind = "b"
    factor = 2
b = B(5)
print(b.kind, b.show(), b.factor, b.x)
