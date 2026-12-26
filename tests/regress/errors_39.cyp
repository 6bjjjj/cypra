# BAD MESSAGE: a child __init__ that forgets super().__init__().
# expected: hint: call super().__init__() first.   actual: __init__ does not set field 'x' on every path; hint: give it a value, or make it optional
class A:
    def __init__(self): self.x = 1
class B(A):
    def __init__(self): self.y = 2
print(B().x)
