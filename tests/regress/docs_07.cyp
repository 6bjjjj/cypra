# Built-in functions are templates that use the names of other built-ins; a variable or function of the user with such a
# name breaks them. EXPECTED (Python): 5 / 2 1 / 1 2 a      ACTUAL: "a value of type int cannot be called" at max(xs).
# With def len(x): return 0 in the module, max([1, 2]) compiles and raises "max() of an empty sequence".
# The same with str -> print(*xs), zip/range/min/len -> map(f, a, b), zip(*rows).
def f(xs: list[int]) -> int:
    len = 3
    return max(xs) + len
print(f([1, 2]))
print(max([1, 2]), min([1, 2]))
def g(xs):
    str = "a"
    print(*xs, str)
g([1, 2])
