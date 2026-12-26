# EXPECTED: compile error
# ACTUAL:   access violation
class N:
    v: int
def f() -> N?: return None
def g(x: N?):
    if x is not None and (x := f()) is None:
        print(x.v)
g(N(1))
