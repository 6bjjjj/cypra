# EXPECTED: S(n=5, m=7.5) first
# ACTUAL:   S(n=0, m=0.0) at -O3: a local struct changed only by a method call inside try is not kept in memory across longjmp (right with --fast)
struct S:
    n: int
    m: float = 0
    def inc(self):
        self.n += 1
        self.m += 1.5
def boom(k: int):
    if k == 5: raise ValueError("x")
def f() -> S:
    s = S(0)
    try:
        while True:
            s.inc()
            boom(s.n)
    except ValueError:
        pass
    return s
def g(xs: list[int]) -> (int, int, float, str):
    s = S(0)
    a = 0
    w = 1.0
    z = ""
    for x in xs:
        try:
            s.inc()
            a += x
            w *= 2
            z += str(x)
            boom(x)
            s.inc()
        except ValueError:
            a += 100
        finally:
            s.n += 1000
    return (s.n, a, w, z)
def h(o: S?) -> int:
    k = 0
    try:
        for i in range(10):
            if (k := i) == 7: raise KeyError("a")
    except KeyError:
        return k
    return -1
def nest() -> str:
    r = ""
    n = 0
    for i in range(3):
        try:
            for j in range(3):
                try:
                    n += 1
                    if j == i: raise ValueError("v")
                    r += f"{i}{j} "
                except ValueError:
                    n += 10
                    if i == 2: raise KeyError("k")
        except KeyError:
            n += 100
    return r + str(n)
print(f(), g([1, 5, 2]), h(None), nest(), "expected S(n=5, m=7.5) (3005, 108, 8.0, '152') 7 01 02 10 12 20 21 139")
