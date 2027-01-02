# An attribute `message` of an exception class is not the text of the exception.
class ApiError(Exception):
    def __init__(self, code, message):
        super().__init__(f"{code}: {message}")
        self.code = code
        self.message = message
class Before(Exception):
    def __init__(self, message, hint=None):
        self.message = message.upper()
        self.hint = hint
        super().__init__(message)
class Same(ValueError):
    def __init__(self, message):
        super().__init__(message)
        self.message = message
class NotFound(ApiError):
    def __init__(self, what): super().__init__(404, what + " not found")
class Fixed(Exception):
    message = "nothing there"
class Only(Exception):
    def __init__(self, message): self.message = message
def show(e):
    try: raise e
    except (ApiError, Before, Same, Fixed, Only) as x: print(type(x).__name__, "|", str(x), "|", x.message, "|", repr(x))
for e in (ApiError(500, "broken"), Before("careful", "h"), Same("text"), NotFound("page"), Fixed("x"), Fixed("y")): show(e)
try: raise ApiError(1, "a")
except Exception as e: print(e, isinstance(e, ApiError) and e.message)
e = ApiError(2, "b")
e.message = "changed"
print(str(e), e.message, Fixed.message, repr(str(Fixed())))
print(str(Only("text")), Only("text").message)
def rename(e):
    e.message = "set"
    e.message += "!"
    return str(e), e.message
print(rename(ApiError(3, "c")), rename(Same("d")))
