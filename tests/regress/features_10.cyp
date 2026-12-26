# EXPECTED: NoneError or compile error
# ACTUAL:   access violation: a guard changes the subject after 'case None' was handled
class N:
    v: int
def f() -> N?: return None
def g(x: N?):
    match x:
        case None: print("none")
        case v if (x := f()) is not None: print("a")
        case w: print(w.v)
g(N(1))
