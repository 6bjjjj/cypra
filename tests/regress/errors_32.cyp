# WRONG RESULT: the return value of __exit__ is ignored.
# expected (Python): True suppresses the exception, prints "after".   actual: ValueError, exit code 1
class Quiet:
    def __enter__(self): return self
    def __exit__(self, a=None, b=None, c=None) -> bool: return True
with Quiet():
    raise ValueError("x")
print("after")
