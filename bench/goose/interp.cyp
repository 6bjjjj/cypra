# enum of references, match
from rng import xs_next, xs_mod

DEPTH = 20                               # BENCH_N
PASSES = 8
M = 1000003                              # keeps every value in range: no overflow

enum Expr:
    Num(v: int)
    Add(l: Expr, r: Expr)
    Mul(l: Expr, r: Expr)
    Neg(of: Expr)

    # The pass number enters at the leaves, so that the eight evaluations are eight different computations.
    def eval(self, p: int) -> int:
        match self:
            case Num(v): return (v + p) % M
            case Add(l, r): return (l.eval(p) + r.eval(p)) % M
            case Mul(l, r): return (l.eval(p) * r.eval(p)) % M
            case Neg(of): return (M - of.eval(p)) % M

count = 0

def build(depth: int, seed: u64) -> Expr:
    global count
    count += 1
    s = xs_next(seed)
    if depth == 0: return Expr.Num(xs_mod(s, 1000))
    k = xs_mod(s, 8)
    if k < 1: return Expr.Neg(build(depth - 1, s))
    a = build(depth - 1, s)
    b = build(depth - 1, xs_next(s))
    return Expr.Add(a, b) if k < 5 else Expr.Mul(a, b)

def main():
    root = build(DEPTH, 12345)
    total = 0
    for p in range(PASSES): total = (total + root.eval(p)) % M
    print(count)
    print(total)
