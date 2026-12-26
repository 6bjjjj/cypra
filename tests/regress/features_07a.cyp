# EXPECTED: compile error
# ACTUAL:   access violation: a walrus in the right operand of and/or does not kill the narrowing
class N:
    v: int
def f() -> N?: return None
def main(c: bool = True):
    x: N? = N(5)
    if c and (x := f()) is None:
        pass
    print(x.v)
main()
