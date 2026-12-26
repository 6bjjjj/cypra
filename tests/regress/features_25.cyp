# EXPECTED: 1 and 3
# ACTUAL:   RecursionError: A.f(b) dispatches to B.f. A.__init__(self, n) is rejected for the same reason
class A:
    n: int = 1
    def f(self) -> int: return self.n
class B(A):
    def f(self) -> int: return A.f(self) + 2
def main():
    b = B()
    print(A.f(b))
    print(b.f())
main()
