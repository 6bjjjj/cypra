# EXPECTED: 2
# ACTUAL:   error: 'f' can reach its end without returning a value
enum C: Red, Green
def f(a: C, b: C) -> int:
    match (a, b):
        case (Red, Red): return 1
        case (Red, Green): return 2
        case (Green, Red): return 3
        case (Green, Green): return 4
print(f(C.Red, C.Green))
