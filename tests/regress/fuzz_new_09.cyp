# wrong-result: a default argument that raises through a built-in check (int(s), xs[9], 1 // z, d[77]) is not evaluated when
# the default is not needed: the exception is lost, and pop() removes the key
# expected (CPython): ERR ERR ERR ERR {1: 10}
# happens:            get 10 / get 10 / next 1 / pop 10 / {}
d = {1: 10}
xs = [1]
s = "x7"
try: print("get", d.get(1, int(s)))
except ValueError: print("ERR")
try: print("get", d.get(1, xs[9]))
except IndexError: print("ERR")
try: print("next", next(iter(xs), xs[9]))
except IndexError: print("ERR")
try: print("pop", d.pop(1, xs[9]))
except IndexError: print("ERR")
print(d)
