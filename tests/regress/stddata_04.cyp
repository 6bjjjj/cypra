# FIXED in the 12:43 compiler.
# Expected: prints 1. The *rest list is empty and its element type is never needed (it could default to anything).
# Happens: error: cannot infer the type of the variable argument  -- at the call f(1).
# Wanted for itertools.chain(a, b, *rest) / product(...), where the fixed parameters may be iterables of different kinds.
def f(a, *rest):
    return a + len(rest)
print(f(1))
