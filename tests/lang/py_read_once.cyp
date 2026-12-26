# Elements that are read again: the second read must see every change of the element, of the index and of the list in between.
class Box:
    def __init__(self) -> None:
        self.xs: list[int] = [3, 0, 0, 5, 0, 7, 0, 0, 9, 2]
        self.ys: list[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
        self.n = 0
    def change(self, i: int) -> int:
        self.xs[i] += 100
        return 1
    def swap(self) -> int:
        self.xs, self.ys = self.ys, self.xs
        return 1
def scan(b: Box, s: int, d: int) -> tuple[int, int, int]:
    xs = b.xs
    s += d
    while xs[s] == 0: s += d
    if xs[s] & 1: return (s, xs[s], xs[s] * 2)
    s -= d
    return (s, xs[s], -1)
def stores(b: Box, i: int) -> list[int]:
    xs = b.xs
    ys = b.xs                                   # the same list
    out = [xs[i + 1]]
    if xs[i + 1] >= 0: ys[i + 1] = 50
    out.append(xs[i + 1])
    if xs[i + 1] > 40: out.append(xs[i + 1] + b.change(i + 1) + xs[i + 1])
    i += 1
    out.append(xs[i + 1])
    xs[i + 1] += 7
    out.append(xs[i + 1])
    ys.append(4)
    out.append(xs[i - 4])
    ys.pop()
    out.append(xs[i - 4])
    return out
def fields(b: Box, i: int) -> list[int]:
    out = [b.xs[i], b.xs[i] + b.swap() + b.xs[i]]
    if b.xs[i] > 0 and b.swap() and b.xs[i] >= 0: out.append(b.xs[i])
    return out
def branches(b: Box, i: int, k: int) -> int:
    xs = b.xs
    n = 0
    if k > 0: n = xs[i]
    n += xs[i] * 10
    if k > 1: xs[i] = 1
    n += xs[i] * 100
    for j in range(3):
        n += xs[i] + xs[j]
        if j == 1: xs[i] += 1
    n += xs[i] if k > 5 or xs[i] > 3 else -xs[i]
    while xs[i] < 12:
        if xs[i] == 8: break
        xs[i] += 1
    return n * 1000 + xs[i]
def least(xs: list[int], at: list[int]) -> int:
    best = at[0]
    for k in range(1, len(at)):
        j = at[k]
        if xs[j] < xs[best]: best = j
        elif xs[j] == xs[best] and j < best: best = j
    return best * 100 + xs[best]
def last_value(b: Box, i: int) -> int:
    x = b.xs[i]
    x += b.xs[i]
    b.xs[i] = x
    return x + b.xs[i]
b = Box()
for s, d in [(0, 1), (0, -1), (9, -1), (3, 1), (3, 2), (-3, -1), (-10, 1)]: print(scan(b, s, d))
for f in (lambda: scan(b, 9, 1), lambda: scan(b, -10, -1), lambda: scan(Box(), 5, 7)):
    try: print(f())
    except IndexError: print("IndexError")
for i in (0, 4, -3, -1): print(stores(Box(), i), fields(Box(), i), branches(Box(), i, 0), branches(Box(), i, 2), branches(Box(), i, 9), last_value(Box(), i))
print(least([5, 3, 8, 3, 1, 1], [0, 3, 1, 2]), least([5, 3, 8, 3, 1, 1], [5, 4, 0, -1]))
def changes(b: Box, n: int):
    for i in range(n):
        b.xs[i] += 10
        yield i
def between(b: Box, k: int) -> list[int]:      # the generator changes the list between two reads
    xs = b.xs
    j = k + 1
    out = [xs[j]]
    for i in changes(b, 4): out.append(xs[j] + i)
    out.append(xs[j])
    g = changes(b, 3)
    if xs[j] > 0 and next(g) == 0 and xs[j - 1] > 0: out.append(xs[j - 1])
    for i in g: out.append(xs[j - 1])
    return out
def between_sums(b: Box, k: int) -> int:
    xs = b.xs
    j = k + 1
    total = xs[j]
    for i in changes(b, 4): total = total * 3 + xs[j] + i
    n = 0
    g = changes(b, 3)
    if xs[j] >= 0:
        for i in g:
            n += xs[j]
            if n > 40: break
    return total * 1000 + n
print(between(Box(), 0), between(Box(), 1), between_sums(Box(), 0), between_sums(Box(), 2))
