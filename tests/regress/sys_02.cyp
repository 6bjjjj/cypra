# expected: 6 3 1 (three un-annotated functions in one list or dict, as two of them work)
# happens:  error: this element is function c but earlier ones are fn(?) -> ?
#           hint: all elements need one type; use a tuple, or an enum for mixed values
def a(x): return x * 2
def b(x): return x + 1
def c(x): return x - 2
for f in [a, b, c]: print(f(3))
table = {"a": a, "b": b, "c": c}
print(table["c"](3))
