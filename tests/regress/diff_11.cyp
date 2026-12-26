# expected (Python): -7.0 2.0 -7.0   -- actual: -8.0 1.0 -8.0
# An int expression with a NEGATIVE literal in a place that wants a float is computed in double:
# the expected type float is pushed into the operands and the literal `-10` becomes -10.0. Wrong above 2**53.
a = 9007199254740993
x: float = a % -10
print(x, float((a + -1) % 10), (a % -10) * 1.0)
