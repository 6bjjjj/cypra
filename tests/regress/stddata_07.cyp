# Expected: int, str, list, dict... as a function without parameters, for defaultdict(int) and defaultdict(list).
# Happens: error: this function does not fit the type fn() -> int   (hint: it takes 1 parameter(s) but will be called with 0)
def make[V](f: fn() -> V) -> V: return f()
print(make[int](int), make[list[int]](list))
