# An operand that is a list is only a reference: what a later operand does to the list counts, for its length, too
def drain(xs: list[int]) -> int:
    xs.pop()
    xs.pop()
    return 2

def grow(xs: list[int]) -> int:
    for k in range(4):
        xs.append(k)
    return len(xs)

def third(xs: list[int], k: int) -> int:
    if k > 100:
        return third(xs, k - 1)
    total = 0
    for q in range(k):
        total += q
        if total > 1000:
            total -= 7
    return total + xs[2]

def operands() -> None:
    xs = [10, 20, 30]
    try:
        print(xs[drain(xs)])
    except IndexError as e:
        print("read", e, xs)
    xs = [10, 20, 30]
    try:
        xs[drain(xs)] = 5
        print("stored")
    except IndexError as e:
        print("store", e, xs)
    xs = [1, 2, 3, 4]
    try:
        xs[drain(xs)] += 100
        print("added")
    except IndexError as e:
        print("add", e, xs)
    xs = [10, 20, 30]
    try:
        print(third(xs, drain(xs)))
    except IndexError as e:
        print("argument", e, xs)
    xs = [1, 2, 3]
    ys = xs + [xs.pop(), xs.pop()]
    print(ys, len(ys) == 5)
    try:
        print(ys[4])
    except IndexError as e:
        print("sum", e)
    xs = [1, 2, 3]
    ys = xs * drain(xs)
    print(ys)
    try:
        print(ys[4])
    except IndexError as e:
        print("repeat", e)
    xs = [10, 20, 30]
    ys = xs[: grow(xs)]
    n = len(ys)
    print(n, n > 3, n & 7, 1 << n, n * 1000000007 % 97)
    xs = [10, 20, 30]
    ys = [1, 2, 3]
    try:
        print((xs if len(ys) > 2 else ys)[drain(xs)])
    except IndexError as e:
        print("either", e, xs)

class Key:
    def __init__(self, v: int, log: list[str]) -> None:
        self.v = v
        self.log = log
    def __eq__(self, other: object) -> bool:
        if self.log:
            self.log.pop()
        return isinstance(other, Key) and self.v == other.v

def comparisons() -> None:
    log = ["a", "b"]
    log.append("c")
    ks = [Key(1, log), Key(2, log)]
    if len(log) >= 3:
        ks.remove(Key(2, log))
        print(len(ks), len(log))
        try:
            print(log[2])
        except IndexError as e:
            print("remove", e)
    log = ["a", "b", "c", "d"]
    ks = [Key(1, log), Key(2, log), Key(2, log)]
    if len(log) == 4:
        print(ks.count(Key(2, log)), len(log))
        try:
            print(log[3])
        except IndexError as e:
            print("count", e)
        if len(log) == 4:
            print("still four")

class Board:
    def __init__(self) -> None:
        self.cells = [1, 0]

def several_names() -> None:
    xs = [1, 2, 3]
    ys = xs
    xs *= 2
    print(len(ys), ys, xs is ys)
    if len(ys) == 3:
        print("three")
    zs = [1, 2, 3]
    us = zs
    zs *= 0
    print(len(us), us)
    try:
        print(us[2])
    except IndexError as e:
        print("times", e)
    vs = [5]
    ws = vs
    vs += [6, 7]
    print(len(ws), len(ws) == 1, ws[2])
    b = Board()
    view = b.cells
    b.cells *= 3
    print(view, b.cells is view)
    rows = [[1], [2, 3]]
    first = rows[1]
    rows[1] *= 2
    print(first, rows)
    n = 3
    xs *= (n := n - 2) + 1
    print(xs, n)
    xs *= -1
    print(xs, ys)

operands()
comparisons()
several_names()
