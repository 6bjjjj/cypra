# EXPECTED: compile error
# ACTUAL:   access violation: walrus to the right of ??
class N:
    v: int
def f() -> N?: return None
def main():
    x: N? = N(5)
    y: int? = 1
    if len("abc") == 3: y = None
    z = y ?? (0 if (x := f()) is None else 1)
    print(z)
    print(x.v)
