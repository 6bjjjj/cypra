class Stop(BaseException): pass
class W:
    def __enter__(self): return self
    def __exit__(self, kind, e, trace):
        print("exit", kind is None, e is None)
        if e is not None: raise ValueError("converted")
try:
    with W(): raise Stop("x")
except ValueError as e: print("ok", e)
class V:
    def __enter__(self): return self
    def __exit__(self, *a): print("plain exit")
try:
    with V(): raise Stop("y")
except Stop as e: print("stop", e)
