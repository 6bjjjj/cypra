# REJECTS VALID: a nested function cannot use a function or variable that the enclosing function defines later.
# expected: prints 1 (Python); or at least the hint: define 'b' before 'a'
# actual:   error: 'b' is not defined; hint: did you mean 'f'?
def f(n: int) -> int:
    def a(k: int) -> int: return 0 if k == 0 else b(k - 1)
    def b(k: int) -> int: return 1 if k == 0 else a(k - 1)
    return a(n)
print(f(5))
