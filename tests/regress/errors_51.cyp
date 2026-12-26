# REJECTS VALID: a field default is ignored as soon as the class has an __init__. Hits every custom exception that does not call super().__init__.
# expected (Python): prints "5" (message keeps its default ""), then 7
# actual:   error: __init__ does not set field 'message' on every path   (the note points at the line that has the default: message: str = "")
class HttpError(Exception):
    def __init__(self, code: int):
        self.code = code
try: raise HttpError(5)
except HttpError as e: print(e.code)
class A:
    x: int = 7
    def __init__(self): pass
print(A().x)
