# expected (Python): KeyError('k') 'k' KeyError(5) 5   -- actual: KeyError("'k'") 'k' KeyError('5') 5  and  k instead of 'k' for a raised one
def tr(f):
    try: f()
    except KeyError as e: print(repr(e), e)
tr(lambda: {"a": 1}["k"])
tr(lambda: {1: 1}[5])
try: raise KeyError("k")
except KeyError as e: print(e)
