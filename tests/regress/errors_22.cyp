# BAD MESSAGE: the usual Python dispatch table.
# expected: hint: annotate it: ops: dict[str, fn(int, int) -> int] = {...}   (that works)
# actual:   error: this element is function <lambda> but earlier ones are function <lambda>; hint: use a tuple, or an enum
ops = {"+": lambda a, b: a + b, "-": lambda a, b: a - b}
print(ops["+"](1, 2))
