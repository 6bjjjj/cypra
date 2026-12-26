# What is known about a number or about the length of a list ends when something changes it, also behind another name.
from collections.abc import Callable
class Box:
    def __init__(self, items: list[int]):
        self.items = items
        self.at = 0
    def drop(self): self.items.pop()
    def last(self) -> int: return self.items[len(self.items) - 1]
class Loud(Box):
    def drop(self):
        self.items.pop()
        self.items.pop()
shared = [1, 2, 3, 4]
def drop_shared(): shared.pop()
def same(xs: list[int]) -> list[int]: return xs
def shorter(xs: list[int]): del xs[0]
def emptied(xs: list[int]):
    yield 1
    xs.clear()
def pick(xs: list[int], i: int) -> int: return xs[i]
def tail(xs: list[int], i: int) -> int:
    if i > 6: return 0
    return xs[i] + tail(xs, i + 1)
def down(xs: list[int], i: int) -> int:
    if i < 0: return 0
    return xs[i] + down(xs, i - 1)
def index(n: int) -> int:
    if n > 3: return n - 1
    return n

def alias(xs: list[int]) -> int:
    ys, n = xs, len(xs)
    ys.pop()
    return xs[n - 1]
def in_list(xs: list[int]) -> int:
    g, n = [xs, [1]], len(xs)
    g[0].pop()
    return xs[n - 1]
def in_field(xs: list[int]) -> int:
    b, n = Box(xs), len(xs)
    b.items.pop()
    return xs[n - 1]
def by_method(xs: list[int]) -> int:
    b, n = Box(xs), len(xs)
    b.drop()
    return xs[n - 1]
def by_child(xs: list[int]) -> int:
    b: Box = Loud(xs)
    n = len(xs) - 1
    b.drop()
    return xs[n - 1]
def in_tuple(xs: list[int]) -> int:
    t, n = (xs, 1), len(xs)
    t[0].pop()
    return xs[n - 1]
def in_dict(xs: list[int]) -> int:
    d, n = {"a": xs}, len(xs)
    d["a"].pop()
    return xs[n - 1]
def by_result(xs: list[int]) -> int:
    n = len(xs)
    same(xs).pop()
    return xs[n - 1]
def by_call(xs: list[int]) -> int:
    n = len(xs)
    shorter(xs)
    return xs[n - 1]
def by_loop(xs: list[int]) -> int:
    n = len(xs)
    for v in emptied(xs): n -= 0
    return xs[n - 1]
def by_next(xs: list[int]) -> int:
    n = len(xs)
    it = emptied(xs)
    next(it)
    for v in it: pass
    return xs[n - 1]
def by_key(xs: list[int], ys: list[int]) -> int:
    n = len(ys)
    def key(x: int) -> int:
        if len(ys) > 1: ys.pop()
        return -x
    xs.sort(key=key)
    return ys[n - 1]
def by_max(xs: list[int], ys: list[int]) -> int:
    n = len(ys)
    def key(x: int) -> int:
        if len(ys) > 1: ys.pop()
        return -x
    m = max(xs, key=key)
    return m + ys[n - 1]
def by_value(xs: list[int], f: Callable[[], None]) -> int:
    n = len(xs)
    f()
    return xs[n - 1]
def by_slice(xs: list[int]) -> int:
    n = len(xs)
    xs[1:3] = []
    return xs[n - 1]
def by_delete(xs: list[int]) -> int:
    n = len(xs)
    del xs[0]
    return xs[n - 1]
def other_list(xs: list[int]) -> int:
    ys = xs[1:]
    return ys[len(xs) - 1]
def by_error(xs: list[int], k: int) -> int:
    i = 0
    try:
        i = len(xs)
        xs[k] = 1
        i = 1
    except IndexError: return xs[i]
    return i
def by_finally(xs: list[int], k: int) -> int:
    i = 0
    while i < len(xs):
        try:
            if xs[i] == k: break
        finally: i += 2
    return xs[i]
def swapped() -> list[int]:
    p = (1, 5)
    out = []
    for _ in range(3):
        p = (p[1], p[0] + 1)
        out += [p[0], p[1]]
    a, b = 3, 8
    a, b = b, a
    a, b = b - a, a
    return out + [a, b]
def expression(xs: list[int], i: int) -> int:             # a statement inside of an expression, after a check
    return xs[i] + sum([xs[j] for j in range(i, i + 2)]) + (xs.pop() if i > 2 else xs[i + 1])
def assigned(xs: list[int], i: int) -> int:
    return xs[i] * (i := i + 1) + xs[i]
def started(xs: list[int], first: int) -> int:
    s = 0
    for i, x in enumerate(xs, first): s += x * xs[i]
    return s
def both(xs: list[int], ys: list[int]) -> int:
    s = 0
    for i, (x, y) in enumerate(zip(xs, ys)): s += x * ys[i] + y * xs[i]
    return s + ys[len(xs) - 1]
def steps(n: int) -> list[int]:
    out = []
    for i in range(n): out += [(i + 1) % n, (i - 1) % n, (i + 2) % n, (i - 2) % n, (i + n) % n, (i - n) % n, (2 * i) % n, i // n]
    return out
def kinds(xs: list[int], k: int) -> int:
    i = len(xs) - 1
    match k:
        case 0: i = i - 1
        case 1 | 2: i = i + k - 1
        case n if n > 5: i = n
        case _: i = 0
    return xs[i]
def filled(n: int, k: int) -> int:
    xs = [i * 2 for i in range(1, n)]
    ys = [x + 1 for x in xs if x > 2]
    zs = [0] * (n - 3)
    return xs[n - 2] + ys[len(ys) - 1] + (zs[k] if k < n else 0)

def in_branch(xs: list[int], i: int) -> int:              # one branch has a check, the other one has none
    a = xs[i + 1] if i + 1 < len(xs) else 100
    b = xs[i] if i < len(xs) else 7
    c = i < len(xs) and xs[i] > 1 or i >= 0 and xs[i - 1] > 0
    return a * 10 + b + i + int(c) + xs[i - 1]

def lent(v: list[int]):                                   # whoever gets the list changes it
    tmp = [0, 0]
    try: yield tmp
    finally:
        v.append(len(tmp))
        v.append(tmp[len(tmp) - 1] if len(tmp) > 0 else -1)
def lent_twice():
    xs = [1, 2, 3]
    for i in range(3):
        yield xs
        if len(xs) > i: xs[i] = len(xs) * 10
    for x in xs:
        yield [x]
        if len(xs) < 9: xs.append(x)
    yield xs

def attempt(name: str, f: Callable[[], str]):
    try: print(name, f())
    except IndexError: print(name, "IndexError")
    except ZeroDivisionError: print(name, "ZeroDivisionError")
def main():
    for name, f in [("alias", alias), ("in_list", in_list), ("in_field", in_field), ("by_method", by_method), ("by_child", by_child), ("in_tuple", in_tuple), ("in_dict", in_dict), ("by_result", by_result),
                    ("by_call", by_call), ("by_loop", by_loop), ("by_next", by_next), ("by_slice", by_slice), ("by_delete", by_delete), ("other_list", other_list)]:
        attempt(name, lambda: str(f([1, 2, 3, 4])))
    attempt("by_key", lambda: str(by_key([3, 1, 2], [7, 8, 9])))
    attempt("by_max", lambda: str(by_max([3, 1, 2], [7, 8, 9])))
    ws = [1, 2, 3]
    attempt("by_value", lambda: str(by_value(ws, lambda: shorter(ws))))
    attempt("by_value", lambda: str(by_value(shared, drop_shared)))
    attempt("by_error", lambda: str(by_error([1, 2], 1)))
    attempt("by_error", lambda: str(by_error([1, 2], 2)))
    attempt("by_finally", lambda: str(by_finally([1, 2, 3, 4], 3)))
    attempt("by_finally", lambda: str(by_finally([1, 2, 3, 4, 5], 3)))
    print(swapped())
    attempt("expression", lambda: str(expression([1, 2, 3, 4], 1)))
    attempt("expression", lambda: str(expression([1, 2, 3, 4], 3)))
    attempt("assigned", lambda: str(assigned([1, 2, 3], 1)))
    attempt("assigned", lambda: str(assigned([1, 2, 3], 2)))
    attempt("started", lambda: str(started([1, 2, 3], 0)))
    attempt("started", lambda: str(started([1, 2, 3], 1)))
    attempt("started", lambda: str(started([1, 2, 3], -1)))
    attempt("both", lambda: str(both([1, 2], [3, 4, 5])))
    attempt("both", lambda: str(both([1, 2, 3, 4], [3, 4, 5])))
    for n in range(6): print(steps(n))
    for k in range(8): attempt("kinds", lambda: str(kinds([4, 5, 6], k)))
    for n in [5, 4, 3, 2, 0]:
        attempt("filled", lambda: str(filled(n, 1)))
        attempt("filled", lambda: str(filled(n, 9)))
    xs = [5, 6, 7]
    attempt("pick", lambda: str(pick(xs, 2) + pick(xs, 0)))
    attempt("pick", lambda: str(pick(xs, 3)))
    attempt("pick", lambda: str(pick(xs, -3)))
    attempt("tail", lambda: str(tail([1] * 7, 0)))
    attempt("tail", lambda: str(tail(xs, 0)))
    attempt("down", lambda: str(down(xs, 2)) + str(down(xs, 1)))
    attempt("down", lambda: str(down(xs, 5)))
    attempt("index", lambda: str(xs[index(2)]) + str([1, 2, 3, 4][index(4)]))
    attempt("index", lambda: str(xs[index(3)]))
    for i in range(6): attempt("in_branch", lambda: str(in_branch([4, 5, 6, 7], i)))
    v: list[int] = []
    for t in lent(v): t.append(7)
    for t in lent(v): t.clear()
    n = 0
    for t in lent_twice():
        n += 1
        if n == 2: t.pop()
        if n == 3: t.extend([8, 9])
        if n > 5: v.append(sum(t))
    print(v)
    b = Box([1, 2, 3])
    b.drop()
    print(b.last(), Loud([1, 2, 3]).last())
main()
