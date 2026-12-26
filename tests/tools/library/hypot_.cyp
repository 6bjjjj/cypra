import sys, math
from fractions import Fraction
def fraction(a: int, b: int, x: float) -> str:
    q = Fraction(a, b)
    out = [str(v) for v in [q == x, q != x, q < x, q <= x, q > x, q >= x, x == q, x < q, x >= q]]
    for f in [lambda: q % x, lambda: q // x, lambda: q + x, lambda: q / x, lambda: x % q, lambda: x // q, lambda: x - q]:
        try: out.append(repr(f()))
        except ZeroDivisionError: out.append("ZeroDivisionError")
    return " ".join(out)
for line in open(sys.argv[1], encoding="utf-8"):
    k, _, rest = line.rstrip("\n").partition("\t")
    if k == "f":
        p = rest.split()
        print(fraction(int(p[0]), int(p[1]), float(p[2])))
        continue
    v = [float(x) for x in rest.split()]
    if k == "2": print(repr(math.hypot(v[0], v[1])))
    elif k == "d": print(repr(math.dist(v[:len(v) // 2], v[len(v) // 2:])))
    else: print(repr(math.hypot(*v)))
