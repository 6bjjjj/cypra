# EXPECTED: compile error (method without a body in a class) or NotImplementedError
# ACTUAL:   bbb, then access violation: runs B.f on an A object
class A:
    n: int
    def f(self) -> str
class B(A):
    s: str = "bbb"
    def f(self) -> str: return self.s
def main():
    xs: list[A] = [B(1), A(2)]
    for x in xs: print(x.f())
main()
