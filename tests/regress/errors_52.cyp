# ACCEPTS WRONG: the result type of __len__ is not checked (__eq__, __lt__, __hash__, __str__ are).
# expected: error: __len__ must return int.   actual: prints a
class A:
    def __len__(self): return "a"
print(len(A()))
