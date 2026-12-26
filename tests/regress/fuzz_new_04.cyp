# rejects-valid: a loop variable that is reused by a later loop with functions of another type.
# expected: prints 1, x (works when the lists hold plain values: 'for f in [1]' ... 'for f in ["x"]')
# happens:  error: this function returns str but int is expected
def a() -> int: return 1
def b() -> str: return "x"
def tr(f): print(f())
for f in [a]: tr(f)
for f in [b]: tr(f)
