# items() of headers is a list: a name may occur several times, and the order counts
from http import Headers
def make(a: str, b: str) -> Headers:
    h = Headers()
    h.add("Set-Cookie", a)
    h.add("Set-Cookie", b)
    return h
h = make("a=1", "b=2")
x, y = h.items(), make("a=1", "b=2").items()
print(x == y, h.items() == make("a=1", "b=2").items(), h.items() == h.items(), h.items() != h.items(), h.items() <= h.items())
print(h.items() == make("b=2", "a=1").items())
