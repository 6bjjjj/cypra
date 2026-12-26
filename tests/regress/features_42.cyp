# EXPECTED: in, exit
# ACTUAL:   error: __exit__() is missing the argument 'exc_type'
class M:
    def __enter__(self): return self
    def __exit__(self, exc_type, exc, tb): print("exit")
with M() as m: print("in")
