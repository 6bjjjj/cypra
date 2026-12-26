# EXPECTED: compile error
# ACTUAL:   compiles; 365653 instead of 3000000: struct method on an element of a shared list
struct S:
    n: int
    @noinline
    def inc(self): self.n += 1
def main():
    ss = [S(0)]
    parallel for i in range(3000000):
        ss[0].inc()
    print(ss[0].n, "expected 3000000")
main()
