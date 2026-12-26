# Counters that start from a constant in front of a loop need no test for overflow. Each part prints what Python prints.
class Cell:
    def __init__(self, alive: bool) -> None:
        self.alive = alive
        self.near: list["Cell"] = []

def around(c: Cell) -> int:
    n = 0
    for x in c.near:
        if x.alive: n += 1
    return n

def of_tuple(t: tuple[int, int, int, int], flags: list[bool]) -> int:
    n = 3
    for k in t: n += int(flags[k])
    return n

def nested(rows: list[list[int]]) -> tuple[int, int, int]:
    total, down, last = 0, 5, 0
    for row in rows:
        last = 0
        for x in row:
            if x > 2: total += 1
            else: down -= 1
            if x == 9: continue
            last = last + 2
            if last > 6: break
    return total, down, last

def restarted(xs: list[int]) -> list[int]:
    # the count goes on behind a restart in an inner block
    out: list[int] = []
    n = 0
    for x in xs:
        n += 1
        if x == 0:
            n = -100
            for y in xs: n -= 1
        out.append(n)
    return out

def as_index(xs: list[int]) -> list[int]:
    n = 0
    out: list[int] = []
    for x in xs:
        if x % 2 == 0: n += 1
        out.append(xs[n - 1])                    # -1 as long as nothing was counted
        out.append(xs[-n])
    return out

def without_end(limit: int) -> int:
    n = 0
    while n < limit: n += 3
    for _ in range(limit): n += 1
    return n

def behind(xs: list[int]) -> int:
    n = 0
    for x in xs: n += 1
    n *= 1000003
    for x in xs: n += 1
    return n

def text(s: str) -> tuple[int, int]:
    vowels = 0
    rest = 0
    for c in s:
        if c in "aeiou": vowels += 1
        elif c != " ": rest += 1
    return vowels, rest

def shared(xs: list[int]) -> int:
    n = 0
    def more() -> None:
        nonlocal n
        n += 1
    for x in xs: more()
    return n

def tried(xs: list[int]) -> int:
    n = 0
    for i in range(len(xs) + 2):
        try:
            n += 1
            if xs[i] < 0: raise ValueError("below")
            n += 1
        except IndexError: n += 100
        except ValueError: n -= 7
    return n

def steps(xs: list[int]):
    n = 0
    for x in xs:
        n += 1
        yield n * x

cells = [Cell(k % 3 == 0) for k in range(20)]
for i in range(20): cells[i].near = [cells[(i + d) % 20] for d in (-3, -1, 1, 6)]
print([around(c) for c in cells])
print(of_tuple((0, 1, 2, 2), [True, False, True]), of_tuple((-1, -2, -3, 0), [True, False, True]))
print(nested([[1, 2, 3], [], [9, 9, 9], [3, 3, 3, 3, 3], [0]]), nested([]))
print(restarted([1, 2, 0, 3, 0, 0, 1]))
print(as_index([1, 3, 4, 6, 7, 8]))
print(without_end(10), without_end(0), behind([4, 5, 6]))
print(text("the quick brown fox"), shared([1, 2, 3]), tried([1, -1, 2]), list(steps([5, 6, 7])))
