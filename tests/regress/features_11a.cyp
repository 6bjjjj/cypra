# EXPECTED: compile error: Paint(green) is not handled
# ACTUAL:   prints red red (falls into undefined behaviour): lower-case variants count as captures in the exhaustiveness check
enum C:
    red
    green
enum P:
    Paint(c: C)
def f(p: P) -> str:
    match p:
        case Paint(red): return "red"
def main():
    print(f(P.Paint(C.red)))
    print(f(P.Paint(C.green)))
