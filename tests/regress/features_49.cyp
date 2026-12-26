# EXPECTED: caught RecursionError
# ACTUAL:   the program ends: 'except Exception' does not catch a stack overflow
def f(n: int) -> int: return f(n + 1) + 1
def main():
    try:
        print(f(0))
    except Exception as e:
        print("caught", type(e))
main()
