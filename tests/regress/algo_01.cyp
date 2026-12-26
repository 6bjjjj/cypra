# EXPECTED: prints 6 and then "other B(s=\"x\")": a capture of one case is not visible in another case, where the name
#           still means the parameter (Python behaves this way; the spec does not forbid the shadowing).
# HAPPENS:  error: 'v' may be used before it is assigned (at the use in 'case _')
enum V:
    A(n: int)
    B(s: str)
def show(v: V) -> str:
    match v:
        case A(v): return str(v + 1)
        case _: return f"other {v}"
print(show(V.A(5)))
print(show(V.B("x")))
