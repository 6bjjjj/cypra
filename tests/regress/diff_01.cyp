# expected (Python): 7 3 5 / 7.5
# actual: compiler panics "unreachable code: float operator" (cgen/ops.rs). Re-using the loop variable `a` later with floats
# turns the literal-int variable of the FIRST loop into a float.
for a in [7]:
    print(a, a // 2, a & 5)
for a in [7.5]:
    print(a)
