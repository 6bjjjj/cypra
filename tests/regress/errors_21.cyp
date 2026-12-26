# REJECTS VALID + internal name in the message: a class used as a value loses its default arguments.
# expected: prints 1 (Python)
# actual:   error: A() is missing the argument '$a0'   (make(A) with 'def make(cls): return cls()' does the same)
class A:
    x: int = 1
k = A
print(k().x)
