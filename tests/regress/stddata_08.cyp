# Expected: __init__ may have an un-annotated parameter (or its own type parameter) when every field is declared, so that
# Counter("hello"), deque(range(3)), BigInt("123") can accept any iterable or type like ordinary template functions do.
# Happens: error: parameter 'items' of __init__ needs a type
class Bag[T]:
    d: dict[T, int]
    def __init__(self, items):
        self.d = {}
        for x in items: self.d[x] = 1
print(Bag[str]("hello").d)
