# Loops for the least or largest element so far that do more than remember it: cgen/under.rs leaves out the rounds that do nothing
import random
def scan(free: list[int], least: int) -> tuple[int, int, int, int]:
    at, c, n = -1, -5, -6
    for c, n in enumerate(free):
        if n < least:
            least, at = n, c
            if n <= 1: break
    return least, at, c, n                                     # the variables of the loop stay where it ended
def scan_by_place(free: list[int], least: int) -> tuple[int, int, int]:
    at, c = -1, -5
    for c in range(3, len(free)):
        if free[c] < least:
            least = free[c]
            at = c
            if least <= 1: break
    return least, at, c
def scan_copy(free: list[int], top: int) -> tuple[int, int, int, int]:
    at, c, x = -1, -5, -6
    for c in range(len(free)):
        x = free[c]
        if top < x:
            top = x
            at = c
            if top > 90: break
    return top, at, c, x
def numbered(xs: list[int], low: int) -> list[tuple[int, int]]:
    out = []
    for i, x in enumerate(xs, 5):
        if low > x:
            out.append((i, x))
            low = x
    return out
def otherwise(xs: list[int], low: int) -> str:
    for x in xs:
        if x < low:
            low = x
            if low == 0: break
    else:
        return f"no zero, {low}"
    return "zero"
def shorter(xs: list[int], low: int) -> tuple[int, int]:      # the list changes in the rounds that do something
    k = 0
    for x in xs:
        k += 1
        if x < low:
            low = x
            xs.pop()
    return low, k
def shorter2(xs: list[int], low: int) -> tuple[int, int, int]:
    x = -1
    for x in xs:
        if x < low:
            low = x + 1
            xs.pop()
            if len(xs) > 0: xs[len(xs) // 2] = low - 3
    return low, x, len(xs)
def both(xs: list[int], ys: list[int]) -> int:                # the limit is another element: no limit that stays
    n = 0
    for i in range(len(xs)):
        if xs[i] < ys[i]:
            ys[i] = xs[i]
            n += 1
    return n
def floats(xs: list[float], low: float) -> tuple[float, int]:
    at = -1
    for i, x in enumerate(xs):
        if x < low:
            low = x
            at = i
            if x < -900.0: break
    return low, at
def upwards(xs: list[float], top: float) -> tuple[float, int]:
    at = -1
    for i, x in enumerate(xs):
        if x > top:
            top = x - 0.5
            at = i * 2
    return top, at
def two_lists(xs: list[int], ys: list[int], low: int) -> tuple[int, int]:
    s = 0
    for x, y in zip(xs, ys):
        if y < low:
            low = y
            s += x % 1000
    return low, s
def past_end(xs: list[int], n: int, low: int) -> str:
    at = -1
    i = -1
    try:
        for i in range(n):
            if xs[i] < low:
                low = xs[i]
                at = i
                if low < 0: break
    except IndexError:
        return f"index {i} {low} {at}"
    return f"{low} {at} {i}"
random.seed(3)
nan = float("nan")
for size in [0, 1, 2, 3, 4, 5, 7, 8, 9, 11, 12, 13, 31, 32, 33, 40, 64, 100, 324]:
    for turn in range(6):
        big = [9, 100, 1000, 3, 2 ** 62, 1][turn]
        xs = [random.randrange(0, big) for _ in range(size)]
        if turn == 3: xs.sort(reverse=True)
        if turn == 4: xs = [x - 2 ** 61 for x in xs]
        ys = [random.randrange(-3, 50) for _ in range(size)]
        lim = [10, 50, 9223372036854775807, 0, 5, 2][turn]
        print(size, turn, scan(xs, lim), scan_by_place(xs, lim), scan_copy(xs, -lim), len(numbered(xs, lim)), otherwise(xs, lim))
        print(shorter(list(xs), lim), shorter2(list(xs), min(lim, 1000)), both(xs, ys), two_lists(xs, ys, lim), past_end(xs, size, lim), past_end(xs, size + 1, lim), past_end(ys, size + 9, 3))
        fs = [random.random() * 2000 - 1000 for _ in range(size)]
        for k in range(size // 9): fs[random.randrange(size)] = [nan, float("inf"), -0.0, 0.0][k % 4]
        print(floats(fs, 5.0), floats(fs, nan), upwards(fs, 0.0), upwards(fs, -0.0), floats([-0.0, 0.0] * size, 0.0))
def tested_first(xs: list[int], n: int, low: int) -> str:     # the first statement may raise in a round whose condition is false
    x = i = -1
    try:
        for i in range(n):
            x = xs[i]
            if xs[i] < low: low = xs[i]
    except IndexError:
        return f"index {i} {x} {low}"
    return f"{i} {x} {low}"
def other_first(xs: list[int], ys: list[int], low: int) -> str:
    x = i = -1
    try:
        for i in range(len(xs)):
            x = ys[i]
            if xs[i] < low: low = xs[i]
    except IndexError:
        return f"index {i} {x} {low}"
    return f"{i} {x} {low}"
for n in [0, 3, 20, 50, 51, 90]:
    print(tested_first(list(range(100, 50, -1)), n, 80), tested_first(list(range(50)), n, 0), other_first([5] * n, list(range(40)), 5), other_first([n - i for i in range(n)], list(range(60)), 7))
def known(seed: int, low: int, stop: int) -> list[int]:       # lists whose length the compiler knows
    xs = [0] * 324
    fs = [0.0] * 200
    random.seed(seed)
    big = [5, 60, 10 ** 6, 10 ** 15][seed % 4]
    for i in range(324): xs[i] = random.randrange(-big, big) if seed % 7 else 400 - i
    for i in range(200): fs[i] = random.random() * 100
    out = []
    at, c, n = -1, -5, -6
    for c, n in enumerate(xs):
        if n < low:
            low, at = n, c
            if n <= stop: break
    out += [low, at, c, n]
    top = -(10 ** 16)
    for c in range(3, 324):
        if xs[c] > top:
            top = xs[c]
            at = c
            if top > -stop: break
    out += [top, at, c]
    for c in range(324):
        n = xs[c]
        if n < top:
            top = n
            xs[323 - c] = n - 1
            at += c
    out += [top, at, c, n, sum(xs)]
    f = 50.0
    for i, x in enumerate(fs):
        if x < f:
            f = x
            at = i
            fs[(i + 40) % 200] = x / 2
    return out + [at, int(f * 1000000)]
for k in range(200):
    print(known(k, [10, 100, 10 ** 17][k % 3], [-5, -50, -(10 ** 16), 2][k % 4]))
