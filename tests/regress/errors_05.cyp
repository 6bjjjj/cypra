# WRONG RESULT: plain assignment to an outer variable in a parallel loop is neither rejected nor visible afterwards.
# expected: compile error ("outer variables are read-only except reductions", SPEC section 11)
# actual:   compiles, prints "last 0"; without 'parallel' it prints 999. Inside a function the same loop is rejected correctly.
last = 0
parallel for i in range(1000):
    last = i
print("last", last)
