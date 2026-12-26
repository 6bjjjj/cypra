# objects with __call__ where a function is expected
struct Add: pass
struct Neg: pass
struct Ufunc[Op]:
    op: Op
    def __call__(self, a, b, out=None):
        if out is None: return _apply(self.op, a, b)
        else:
            out[0] = _apply(self.op, a, b)
            return out
    def reduce(self, xs, keep: Literal = False):
        r = xs[0]
        for x in xs[1:]: r = _apply(self.op, r, x)
        if keep: return [r]
        else: return r
def _apply(op, a, b):
    if isinstance(op, Add): return a + b
    else: return a - b
add = Ufunc(Add())
sub = Ufunc(Neg())
from functools import reduce
print(add(1, 2), add(1.5, 2), add.reduce([1, 2, 3]), add.reduce([1, 2], keep=True), sub(3, 1), add(1, 2, out=[0]))
def f(x: int) -> int: return add(x, 1)
t = spawn f(3)
print(t.join(), parallel [add(i, 1) for i in range(3)])
total = 0
parallel for i in range(100): total += add(i, 1)
print(total, reduce(add, [1, 2, 3]), list(map(add, [1, 2], [3, 4])))
def g(f, x): return f(x, x)
print(g(add, 4))
h: fn(int, int) -> int = add
print(h(1, 2))
