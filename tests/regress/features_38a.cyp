# EXPECTED: 3 2
# ACTUAL:   error: this match does not handle every Some; and for C? with None, Red, Green
enum Opt[T]:
    Some(v: T)
    Nothing
enum C: Red, Green
def f(o: Opt[Opt[int]]) -> int:
    match o:
        case Some(Some(v)): return v
        case Some(Nothing): return -1
        case Nothing: return -2
def g(c: C?) -> int:
    match c:
        case None: return 0
        case Red: return 1
        case Green: return 2
print(f(Opt.Some(Opt.Some(3))), g(C.Green))
