# EXPECTED: compile error (or 1000 and 1000)
# ACTUAL:   0 and 0: changes of an outer struct in a parallel loop are lost silently. Also self.n += 1 in a struct method
struct S:
    n: int
    def inc(self): self.n += 1
def main():
    s = S(0)
    parallel for i in range(1000):
        s.n += 1
    print("field", s.n)
    s = S(0)
    parallel for i in range(1000):
        s.inc()
    print("method", s.n)
main()
