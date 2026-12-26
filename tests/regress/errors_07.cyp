# UNSOUND: a variable assigned with ':=' in the unevaluated tail of a chained comparison counts as assigned.
# expected: error: 'x' may be used before it is assigned (as for 'and'/'or')
# actual:   check passes, "fatal: internal error (access violation)", exit code 3
def f(n: int):
    if 0 < n < len(x := "abc"): pass
    print(x + "!")
f(0)
