# expected: prints 6 s! none 2 z!    (isinstance(x, str) of an int? is always False)
# happens:  "unsupported operand types for '+': int and str" while checking f(int?): isinstance() of an optional with a class that does
#           not fit counts as possible, and narrows x to int inside of the str branch. Also after 'if x is None: return'.
#           json.of(x) and json.dumps() for an optional were broken by it (worked around in std/json.cyp).
def f(x):
    if isinstance(x, str): return x + "!"
    elif isinstance(x, int): return str(x + 1)
    return "none"
a: int? = 5
b: str? = "s"
print(f(a), f(b), end=" ")
a = None
print(f(a), f(1), f("z"))
