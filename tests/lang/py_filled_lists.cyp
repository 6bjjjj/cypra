# Functions that make a list, let others fill it and return it (cgen/makers.rs): the list of the caller is on the stack, on the heap, kept by
# others, made again in every round and in every call of a function that calls itself.
class Tree:
    def __init__(self, n: int) -> None:
        self.n = n
        self.kept: list[list[int]] = []
        self.last: list[int] = [7]
    def fill(self, out: list[int], more: bool) -> None:
        out.clear()
        for i in range(self.n % 40): out.append(i * self.n)
        if more: out.append(-1)
        if self.n % 5 == 0: del out[3:]
    def items(self, more: bool = False) -> list[int]:
        out: list[int] = []
        self.fill(out, more)
        return out
    def texts(self, n: int) -> list[str]:
        out: list[str] = []
        self.write(out, n * 2)
        return out
    def write(self, out: list[str], n: int) -> None:
        for i in range(n): out.append(f"text number {i} of {self.n}")
    def keep(self, n: int) -> list[int]:
        out: list[int] = []
        self.hold(out, n)
        return out
    def hold(self, out: list[int], n: int) -> None:
        for i in range(n): out.append(i)
        self.kept.append(out)
    def broken(self, n: int) -> list[int]:
        out: list[int] = []
        self.fail(out, n)
        return out
    def fail(self, out: list[int], n: int) -> None:
        for i in range(n):
            if i == 30: raise ValueError(f"after {len(out)}")
            out.append(i)
def count(t: Tree, depth: int) -> int:
    t.n = (t.n * 7 + depth) % 97
    items = t.items(depth % 2 == 0)
    if depth == 0: return len(items)
    total = 0
    for x in items[:3]: total += count(t, depth - 1) + x % 5
    items = t.items()
    items.append(total)
    return total + len(items) + sum(items) % 11
def deep(t: Tree, n: int) -> int:                 # much deeper than the lists have room on the stack
    items = t.items(True)
    if n == 0: return len(items)
    k = deep(t, n - 1) % 100003
    return k * 3 + len(items) + items[-1] + items[0]
def rounds(t: Tree) -> None:
    items: list[int] = []
    for n in (3, 38, 5, 39, 0, 12):
        old = items
        t.n = n
        items = t.items()
        print(n, len(old), len(items), items[-2:], old[:2])
    items = t.keep(4)
    items.append(100)
    items = t.keep(2)
    items.append(200)
    print(t.kept, items)
def words(t: Tree, n: int) -> int:
    w = t.texts(n)
    if n > 0: words(t, n - 1)
    more: list[str] = []
    t.write(more, n)
    print(n, len(w), w[-1] if w else "none", "+".join(more)[-20:])
    return len(w)
def caught(t: Tree, n: int) -> list[int]:
    items = [1, 2, 3]
    try: items = t.broken(n)
    except ValueError as e: print(e, items)
    return items
def twice(t: Tree) -> None:
    a = t.items()
    b = t.items()
    a.append(5)
    print(a == b, a is b, len(a) - len(b))
    a = b
    b = t.items()
    b.append(6)
    print(len(a), len(b), a is b)
t = Tree(31)
print(count(t, 7), t.n)
t.n = 33
print(deep(t, 900))
rounds(t)
words(t, 4)
print(caught(t, 5), caught(t, 40))
t.n = 8
twice(t)
print(len(t.items()), [x for x in t.items(True)], t.last)
