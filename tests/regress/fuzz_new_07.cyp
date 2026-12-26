# rejects-valid: a list (or dict) of three functions whose second element is a lambda or un-annotated
# expected: prints [3, 6, -2]  (accepted when the lambda is last: [add1, neg, lambda q: q * 3], or with only two elements)
# happens:  error: this element is function neg but earlier ones are fn(?) -> ?
def add1(x: int) -> int: return x + 1
def neg(x: int) -> int: return -x
fs = [add1, lambda q: q * 3, neg]
print([f(2) for f in fs])
