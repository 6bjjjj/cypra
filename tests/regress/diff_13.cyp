# expected: 8.0 1.0 (Python prints 8 1)   -- actual: compiler panics "unreachable code: float operator" (cgen/ops.rs:88)
x: float = 1 << 3
def f(q: float) -> float: return q
print(x, f(5 & 3))
