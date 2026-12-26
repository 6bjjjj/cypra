# expected (Python): [6, 10] / 5 6 / 12 / 6 10
# actual: all rejected. "this element is function <lambda> but earlier ones are function <lambda>", "this function returns function
# <lambda> here but function <lambda> elsewhere"; the hint ("use a tuple, or an enum") does not help. Works only with an explicit fn type.
# Two unannotated functions meeting in a list, dict, `a if c else b` or several returns should join to fn(...) from the first use.
fs = [lambda x: x + 1, lambda x: x * 2]
print([f(5) for f in fs])
def add(a, b): return a + b
def mul(a, b): return a * b
ops = {"+": add, "*": mul}
print(ops["+"](2, 3), ops["*"](2, 3))
g = add if 1 > 2 else mul
print(g(3, 4))
def pick(n):
    if n == 0: return lambda x: x + 1
    return lambda x: x * 2
print(pick(0)(5), pick(1)(5))
