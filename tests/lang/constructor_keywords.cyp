# **keywords and marked parameters in constructors of classes with declared fields; loops over keywords that a call does not have
class Bag[T]:
    _d: dict[T, int]
    def __init__(self, items=None, **more):
        self._d = {}
        if items is not None:
            for x in items: self._d[x] = self._d.get(x, 0) + 1
        for k, n in more.items(): self._d[k] = n
    def __repr__(self) -> str: return f"Bag({self._d})"
print(Bag([1, 2]), Bag(a=3, b=4), Bag("abc", d=5), Bag((1.5, 1.5)))
class Table:
    names: list[str]
    def __init__(self, head: Items, wide: Literal = False):
        self.names = _names(head)
        if wide: self.names.append("...")
def _names(x) -> list[str]:
    if isinstance(x, ((),)): return []
    elif isinstance(x, tuple): return [str(x[0])] + _names(x[1:])
    else: return [str(v) for v in x]
print(Table(["a", 1, 2.5]).names, Table(["x"], wide=True).names)
def show(title, **options):
    print(title, len(options), end=":")
    for k in options: print(k, end=" ")
    for k, v in options.items(): print(k, v, end=" ")
    print()
show("none")
show("two", a=1, b=2)
