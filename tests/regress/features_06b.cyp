# EXPECTED: compile error
# ACTUAL:   access violation: the same with isinstance, a C object is used as a B
class A:
    n: int
class B(A):
    s: str = "bbb"
class C(A):
    k: int = 77
def f(x: A):
    if isinstance(x, B):
        for x in [A(1), C(2)]:
            pass
        print(x.s)
f(B(1))
