# UNSOUND: data race accepted. The race filter compares static types: an object changed through its base class
# (inherited method, base-typed parameter or variable) is not recognised as an object reachable from the captured list.
# expected: compile error "data race" (as when the method is defined in Derived itself)
# happens:  accepted; prints a number far below 300000
class Base:
    n: int = 0
    def bump(self, k: int):
        s = str(k)
        self.n += len(s) - len(s) + 1
class Derived(Base):
    k: int = 0
def go(h: list[Derived]):
    parallel for i in range(300000): h[0].bump(i)
    print(h[0].n)
go([Derived()])
