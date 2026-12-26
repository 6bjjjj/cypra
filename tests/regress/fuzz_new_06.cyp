# wrong-result: round(int, -n) near the minimum of int, and 0 / big negative int
# expected (CPython): -9223372036854775800  -9000000000000000000 | -9223372036854775800 -9000000000000000000 | -0.0 -0.0
# happens: see below
def r(a: int, d: int) -> str:
    try: return str(round(a, d))
    except OverflowError: return "OverflowError"
a = -9223372036854775807
b = a - 1
print(r(a, -2), r(a, -18), "|", r(b, -2), r(b, -18), "|", 0 / -5, 0 / -9007199254740993)
print(r(a, -1), r(b, -1), r(a, -3), r(a, -17), r(-a, -2), r(-a, -3))
