# UNSOUND: same cause as bug_01, with a reference stored by another thread. Worker heaps are thrown away after the loop,
# so the main thread is left with dangling pointers.
# expected: compile error "data race"
# happens:  accepted; access violation or lists with foreign contents at run time
class Base:
    xs: list[int]
    def put(self, k: int): self.xs = [k + q for q in range(50)]
class Derived(Base):
    k: int = 0
def go(h: list[Derived]):
    bad = 0
    keep: list[list[int]] = []
    for r in range(50):
        parallel for i in range(len(h)): h[i].put(i)
        parallel for i in range(5000):
            junk = [7] * 50
        for i in range(len(h)):
            ys = h[i].xs
            if len(ys) != 50 or ys[3] != i + 3: bad += 1
    print("corrupted lists:", bad)
go([Derived([1]) for q in range(5000)])
