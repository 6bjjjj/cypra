# EXPECTED: compile error
# ACTUAL:   access violation: walrus in a while condition
class N:
    v: int
def f() -> N?: return None
def main():
    x: N? = N(5)
    n = 0
    while x.v < 0 or (x := f()) is None:
        n += 1
        if n > 3: break
    print(n)
