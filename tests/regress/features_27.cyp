# EXPECTED: 2 and 11 (closures share variables), or a compile error
# ACTUAL:   1 and 3: closure and function have separate copies of the struct
struct P:
    x: int
def main():
    s = P(1)
    def f():
        s.x += 1
        return s.x
    f()
    print(s.x)
    s.x = 10
    print(f())
main()
