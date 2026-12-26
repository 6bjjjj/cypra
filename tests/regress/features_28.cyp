# EXPECTED: 5 6 7
# ACTUAL:   the C compiler rejects the generated code: lvalue required. d['a'].inc() alone compiles and is lost silently
struct S:
    n: int
    def inc(self): self.n += 1
d = {"a": S(1)}
d["a"].n = 5
print(d["a"].n)
d["a"].inc()
print(d["a"].n)
d["a"].n += 1
print(d["a"].n)
