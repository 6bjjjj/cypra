# EXPECTED: compile error
# ACTUAL:   prints red red red: 'case Red' on a C? counts as a capture
enum C:
    Red
    Green
def f(c: C?) -> str:
    match c:
        case Red: return "red"
def main():
    print(f(C.Red))
    print(f(C.Green))
    print(f(None))
