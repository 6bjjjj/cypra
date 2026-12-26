# expected: prints 6 4 (Python does)
# happens:  "this element is function f but earlier ones are fn(?) -> ?". Two elements work in any combination; the third one fails
#           when the first two were lambdas (the usual table of handlers), both in a list and in a dict
def f(v): return v + 1
D = {"double": lambda v: v * 2, "triple": lambda v: v * 3, "next": f}
print(D["double"](3), D["next"](3))
