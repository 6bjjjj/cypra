# EXPECTED: compile error
# ACTUAL:   prints red red: the same inside a tuple
enum C: Red, Green
def g(c: C?, k: int) -> str:
    match (c, k):
        case (Red, _): return "red"
print(g(C.Red, 1))
print(g(C.Green, 1))
