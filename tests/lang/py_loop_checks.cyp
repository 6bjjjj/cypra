# Checks of indices that move in front of loops, or away: every function breaks something that such an analysis could take for granted.
from collections.abc import Callable
class Grid:
    def __init__(self, w: int, h: int):
        self.w = w
        self.h = h
        self.cells = [(x * 7 + 3) % 10 for x in range(w * h)]
    def at(self, x: int, y: int) -> int: return self.cells[y * self.w + x]
    def put(self, x: int, y: int, v: int): self.cells[y * self.w + x] = v
    def total(self) -> int:
        s = 0
        for y in range(self.h):
            for x in range(self.w): s += self.at(x, y) * (x + 1)
        return s
    def narrower(self) -> int:              # the width changes while the loop runs
        s = 0
        for y in range(self.h):
            for x in range(self.w): s = s * 3 % 1009 + self.cells[y * self.w + x]
            if self.w > 2: self.w -= 1
        return s
    def replaced(self) -> int:              # so does the list
        s = 0
        for i in range(self.w * self.h):
            s += self.cells[i]
            if i == 5: self.cells = [1] * 8
        return s
    def shrink(self): self.cells.pop()
    def shrinking(self) -> int:
        s = 0
        for i in range(self.w * self.h):
            s += self.cells[i]
            self.shrink()
        return s

def one_name(xs: list[int], m: list[int], n: int) -> int:  # the same variable in a loop whose range is known and in one where it is not
    for y in range(n):
        for x in range(10): xs[x] += 1
        for x in range(0, m[y], 2): xs[x] = 2
    return x
def before(xs: list[int], n: int) -> int:                  # used before the loop that sets it
    x = 1000000
    for y in range(n):
        if y == 2: xs[x] = 5
        for x in range(10): xs[x] = 1
        x = 1000000
    return x
def from_list(xs: list[int], m: list[int], n: int) -> int:
    x = 0
    for y in range(n):
        for x in range(10): xs[x] = 1
        for x in m: xs[x] = 5
    return x
def wraps(xs: list[int]) -> int:                           # xs[-1] is the last element
    s = 0
    for i in range(len(xs)): s = s * 2 + xs[i - 1]
    for i in range(len(xs)): s = s * 2 + xs[i - 2]
    return s
def neighbours(g: list[list[int]]) -> int:
    h, s = len(g), 0
    w = len(g[0])
    for y in range(h):
        for x in range(w):
            if y > 0: s += g[y - 1][x]
            if y + 1 < h: s += 2 * g[y + 1][x]
            if x > 0 and g[y][x - 1] > 1: s += 3
            if x < w - 1: s += 4 * g[y][x + 1]
            if not (x == 0 or x == w - 1): s += g[y][x - 1] - g[y][x + 1]
            s += g[(y + 1) % h][(x - 1) % w]
    return s
def round_about(g: list[list[int]], n: int, m: int) -> int:
    s = 0
    for y in range(n):
        for x in range(m):
            for dy in range(-1, 2):
                for dx in range(-1, 2): s += g[(y + dy) % n][(x + dx) % m] * (dx + 2)
    return s
def rows(g: list[list[int]], n: int, m: int) -> int:       # the rows may be of any length
    s = 0
    for i in range(n):
        for j in range(m):
            s += g[i][j]
            g[i][j] = i
    return s
def new_rows(g: list[list[int]], n: int, m: int) -> int:   # a row is replaced by a shorter one
    s = 0
    for i in range(n):
        for j in range(m):
            s += g[i][j] + g[n - 1][j]
            if i == 1 and j == 1: g[n - 1] = [7, 7, 7]
    return s
def growing(xs: list[int]) -> int:
    s = 0
    for i, x in enumerate(xs):
        s += x * i
        if len(xs) < 20: xs.append(x + 1)
        s += xs[i + 1] if i + 1 < len(xs) else 0
    return s
def shrinking(xs: list[int]) -> int:
    s = 0
    for i, x in enumerate(xs):
        s += x + xs[i]
        if i % 3 == 0: xs.pop()
    return s
def other_name(xs: list[int], ys: list[int]) -> int:       # ys may be xs
    s = 0
    for i in range(len(xs)):
        s += xs[i]
        if i % 2 == 0: ys.pop()
    return s
def swapped(xs: list[int], ys: list[int]) -> int:          # the variable gets another list
    s = 0
    for i in range(len(xs)):
        s = s * 3 % 1000 + xs[i]
        if i == 2: xs, ys = ys, xs
    return s
def limit(xs: list[int], n: int) -> int:                   # the limit of the inner loop moves
    s = 0
    for i in range(6):
        for j in range(n): s += xs[j] * (i + 1)
        n += 1
    return s
def own_step(xs: list[int], k: int) -> list[int]:
    out: list[int] = []
    for i in range(0, len(xs), k): out.append(xs[i])
    for i in range(len(xs) - 1, -1, k - 4): out.append(xs[i])
    return out
def backwards(xs: list[int], c: int, w: int) -> int:
    s = 0
    for i in range(c, w - 1, -1): s = s * 2 % 1009 + xs[i - w]
    for i in reversed(range(1, len(xs))): s = s * 2 % 1009 + xs[i] - xs[i - 1]
    return s
def set_in_round(xs: list[int], w: int, h: int) -> int:    # the index is computed in every round, and changed in some
    s = 0
    for y in range(h):
        for x in range(w):
            i = y * w + x
            s += xs[i]
            if xs[i] == 9: i += w
            s += xs[i]
            j = i - x
            s += xs[j]
    return s
def stale(xs: list[int], n: int) -> int:                   # the value of the round before
    s, j = 0, 2
    for i in range(n):
        s = s * 3 % 1009 + xs[j]
        j = i * 2
    return s
def partial(xs: list[int], n: int) -> str:                 # what happened before the error stays
    try:
        for i in range(n):
            xs[i] = -xs[i]
            xs[i + 1] += 1
    except IndexError: return f"stopped {xs}"
    return f"done {xs}"
def early(xs: list[int], v: int) -> int:
    for i in range(1000):
        if xs[i] == v: return i
    return -1
def ends(xs: list[int], v: int) -> str:
    for i in range(len(xs)):
        if xs[i] < 0: continue
        if xs[i] == v: break
    else: return "none"
    return f"at {i}"
def shared(n: int) -> int:                                 # variables that an inner function changes
    xs = [1, 2, 3, 4, 5]
    k = 0
    def move():
        nonlocal k, xs
        k += 1
        if k == 3: xs = [9, 9]
    s = 0
    for i in range(n):
        s += xs[i] * k
        move()
    return s
def by_value(f: Callable[[list[int]], int], xs: list[int]) -> int:
    s = 0
    for i in range(len(xs)):
        s += xs[i]
        if i == 1: s += f(xs)
    return s
def shorten(xs: list[int]) -> int:
    del xs[2:]
    return len(xs)
def walk(xs: list[int], n: int):
    for i in range(n):
        yield xs[i]
def search(xs: list[int], x: int) -> int:
    lo, hi = 0, len(xs)
    while lo < hi:
        mid = (lo + hi) // 2
        if xs[mid] < x: lo = mid + 1
        else: hi = mid
    return lo
def search_wrong(xs: list[int], x: int) -> int:            # one place too far
    lo, hi = 0, len(xs)
    while lo <= hi:
        mid = lo + (hi - lo) // 2
        if xs[mid] < x: lo = mid + 1
        else: hi = mid - 1
    return lo
def insertion(xs: list[int]) -> list[int]:
    for i in range(1, len(xs)):
        x, j = xs[i], i - 1
        while j >= 0 and xs[j] > x:
            xs[j + 1] = xs[j]
            j -= 1
        xs[j + 1] = x
    return xs
def partition(xs: list[int], lo: int, hi: int):
    if lo >= hi: return
    p, i, j = xs[(lo + hi) // 2], lo, hi
    while i <= j:
        while xs[i] < p: i += 1
        while xs[j] > p: j -= 1
        if i <= j:
            xs[i], xs[j] = xs[j], xs[i]
            i += 1
            j -= 1
    partition(xs, lo, j)
    partition(xs, i, hi)
def ring(n: int, k: int) -> list[int]:
    buf, at, out = [0] * n, 0, 0
    for i in range(k):
        at = (at + 1) % n
        buf[at] += i
        out = (out - 1) % n
        buf[out] -= i
        out = (out + 5) % n
    return buf

def guarded(g: list[list[int]], xs: list[int], n: int, m: int) -> int:  # the row exists only if the condition is true
    s = 0
    for i in range(len(xs)):
        if n > 0: s += g[min(n, n - 1)][m]
        if n < len(g):
            for j in range(m): s += g[n][j] * xs[i]
        if n == 2: s += g[n][0]
    return s

def filtered(xs: list[int], n: int) -> list[int]:
    a = [xs[i - 1] for i in range(n) if i > 0]
    b = [xs[i + 1] for i in range(n) if i + 1 < n]
    c = [xs[i] for i in range(n * 2) if i < n]
    return a + b + c

def attempt(name: str, f: Callable[[], str]):
    try: print(name, f())
    except IndexError: print(name, "IndexError")
    except ValueError: print(name, "ValueError")
    except ZeroDivisionError: print(name, "ZeroDivisionError")

def main():
    a = Grid(5, 4)
    print(a.total(), a.narrower(), a.w)
    attempt("replaced", lambda: str(Grid(3, 4).replaced()))
    attempt("shrinking grid", lambda: str(Grid(4, 4).shrinking()))
    b = Grid(3, 3)
    b.w = 4
    attempt("too wide", lambda: str(b.total()))
    for m in [[4, 4, 4], [10, 10, 4000000], [12, 0, 22]]:
        xs = [0] * 20
        attempt("one name", lambda: str(one_name(xs, m, 3)))
        attempt("from list", lambda: str(from_list(xs, m, 1)))
        print(xs)
    xs = [0] * 12
    attempt("before", lambda: str(before(xs, 3)))
    attempt("before", lambda: str(before(xs, 2)))
    print(xs)
    print(wraps([3, 1, 4, 1, 5]), wraps([7, 8]))
    attempt("wraps", lambda: str(wraps([7])))
    for h, w in [(1, 1), (1, 4), (4, 1), (3, 5)]:
        g = [[(y * 3 + x * 5) % 7 for x in range(w)] for y in range(h)]
        print(h, w, neighbours(g), round_about(g, h, w))
        attempt("rows", lambda: str(rows(g, h, w)))
        attempt("rows", lambda: str(rows(g, h + 1, w)))
        attempt("rows", lambda: str(rows(g, h, w + 1)))
        attempt("round about", lambda: str(round_about(g, h, 0)) + str(round_about(g, h + 1, w)))
        print(g)
    uneven = [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10], [11, 12, 13, 14]]
    attempt("uneven", lambda: str(rows(uneven, 4, 4)))
    print(uneven)
    print(rows(uneven, 4, 2), uneven)
    same = [[1, 2, 3, 4]] * 4
    print(rows(same, 4, 4), same)
    attempt("new rows", lambda: str(new_rows([[1, 2, 3, 4] for _ in range(4)], 4, 4)))
    print(new_rows([[1, 2, 3] for _ in range(4)], 4, 3))
    print(growing([1, 2, 3]))
    attempt("shrinking", lambda: str(shrinking([5, 6, 7, 8, 9, 10, 11])))
    ys = [1, 2, 3, 4, 5, 6, 7, 8]
    attempt("other name", lambda: str(other_name(ys, [0] * 9)))
    attempt("other name", lambda: str(other_name(ys, ys)))
    print(ys)
    attempt("swapped", lambda: str(swapped([1, 2, 3, 4, 5], [6, 7, 8, 9])))
    print(swapped([1, 2, 3], [6, 7, 8, 9, 10, 11]))
    print(limit([1] * 8, 3))
    attempt("limit", lambda: str(limit([1] * 7, 3)))
    print(own_step([1, 2, 3, 4, 5, 6, 7], 3), own_step([1, 2, 3], 1))
    attempt("no step", lambda: str(own_step([1, 2, 3], 0)))
    attempt("no step", lambda: str(own_step([1, 2, 3], 4)))
    print(backwards([1, 2, 3, 4, 5, 6], 7, 3), backwards([1, 2, 3], -1, 0))
    attempt("backwards", lambda: str(backwards([1, 2, 3, 4, 5, 6], 9, 3)))
    print(set_in_round([1, 9, 3, 4, 5, 6], 3, 2))
    attempt("set in round", lambda: str(set_in_round([1, 2, 3, 4, 9, 6], 3, 2)))
    print(stale([1, 2, 3, 4, 5, 6, 7, 8], 5))
    attempt("stale", lambda: str(stale([1, 2, 3, 4, 5, 6, 7, 8], 6)))
    print(partial([1, 2, 3, 4], 3), partial([1, 2, 3, 4], 4), partial([1, 2, 3, 4], 9))
    attempt("early", lambda: str(early([5, 6, 7], 7)) + str(early([5, 6, 7], 8)))
    print(ends([3, -1, 5], 5), ends([3, -1, 5], 6), ends([], 6))
    print(shared(2))
    attempt("shared", lambda: str(shared(5)))
    attempt("by value", lambda: str(by_value(shorten, [1, 2, 3, 4])))
    print(by_value(len, [1, 2, 3, 4]))
    print(list(walk([1, 2, 3], 2)))
    attempt("walk", lambda: str(sum(walk([1, 2, 3], 4))))
    print([search([1, 3, 5, 7, 9], x) for x in range(11)], search([], 3))
    attempt("search", lambda: str([search_wrong([1, 3, 5, 7, 9], x) for x in range(9)]))
    attempt("search", lambda: str(search_wrong([1, 3, 5, 7, 9], 10)))
    print(insertion([5, 2, 8, 1, 9, 3]), insertion([]), insertion([1]))
    for n in range(-1, 4): attempt("guarded", lambda: str(guarded([[4, 5], [6, 7]], [1, 2, 3], n, 1)))
    print(guarded([[4]], [1, 2], 0, 0), guarded([], [1, 2], 0, 0))
    print(filtered(list(range(30)), 30) == list(range(29)) + list(range(1, 30)) + list(range(30)), filtered([5], 1), filtered([], 0))
    attempt("filtered", lambda: str(filtered(list(range(30)), 31)))
    zs = [(i * 7919) % 101 for i in range(60)]
    partition(zs, 0, len(zs) - 1)
    print(zs)
    attempt("partition", lambda: str(partition(zs, 0, len(zs))))
    print(ring(4, 9), ring(1, 5))
    attempt("ring", lambda: str(ring(0, 3)))
main()
