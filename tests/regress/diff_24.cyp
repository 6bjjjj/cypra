# expected (Python): cleanup / after   -- actual: ValueError escapes
# __exit__ returning True must suppress the exception; Cypra calls it but ignores the result.
# Python's required signature `def __exit__(self, exc_type, exc, tb)` is rejected too: "__exit__() is missing the argument 'exc_type'".
class Suppress:
    def __enter__(self): return self
    def __exit__(self, a=None, b=None, c=None):
        print("cleanup")
        return True
with Suppress():
    raise ValueError("x")
print("after")
