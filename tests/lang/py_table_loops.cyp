# Loops over a few constants around a place (cgen/few.rs): the places lie inside of the list, before it (a negative index counts from the end),
# behind it, or on both sides, and the loops stop, go on, return and raise in the middle.
STEPS = (1, -1, 16, -16)
class Tables:
    def __init__(self) -> None:
        self.near: list[int] = [1, -1, 8, -8]
        self.across: list[int] = [9, 7, -7, -9]
        self.around: list[int] = self.near + self.across
        self.ways: list[list[int]] = [[], self.near, self.across, self.around]
class Field:
    def __init__(self, seed: int) -> None:
        self.tables = Tables()
        self.cells: list[int] = [0] * 64
        self.free: list[int] = []
        for i in range(64):
            seed = seed * 48271 % 2147483647
            self.cells[i] = seed % 7 if seed % 3 == 0 else 0
        for i in range(20): self.free.append(i % 3)

def touches(f: Field, at: int, what: int) -> int:
    cells = f.cells
    n = 0
    for d in f.tables.around:
        if cells[at + d] == what: n += d * d
    return n
def first(f: Field, at: int, what: int) -> int:
    cells = f.cells
    for d in f.tables.around:
        if cells[at - d] == what: return d
    return 99
def rays(f: Field, at: int) -> list[int]:
    cells = f.cells
    out: list[int] = []
    for d in f.tables.across:
        s = at + d
        while cells[s] == 0: s += d
        out.append(s)
        out.append(cells[s])
    return out
def ways(f: Field, at: int, kind: int) -> int:
    cells = f.cells
    total = 0
    for d in f.tables.ways[kind]:
        if d == 7 and total % 2: continue
        t = at + d
        while cells[t] == 0 and total < 1000:
            total += t
            t += d
        if cells[t] > 3: break
        total += cells[t] * 3
    else: total += 100000
    return total
def writes(f: Field, at: int) -> int:
    cells = f.cells
    last = 0
    for d in STEPS:
        cells[at + d] += d
        last = cells[at + d]
        if last > 14: cells[at + d + 1] = 0
    return last
def grows(f: Field, at: int) -> int:
    free = f.free
    n = 0
    for d in (1, 2, 3):
        n += free[at + d]
        free.append(n)
    for d in (3, 2, 1): n = n * 3 + free[len(free) - d] + free[-d]
    return n
def moves(f: Field, at: int) -> int:           # the variable that the places belong to changes in the loop
    cells = f.cells
    n = 0
    for d in (1, 1, 2, 9):
        n = n * 2 + cells[at + d]
        at += d
    return n
def guarded(f: Field, at: int) -> int:
    cells = f.cells
    n = 0
    for d in STEPS:
        if 0 <= at + d < 64 and cells[at + d]: n += at + d
        elif at + d < 0: n -= 1
    return n

def trial(name: str, g, f: Field, at: int):
    try: print(name, at, g(f, at), sum(f.cells), len(f.free))
    except IndexError: print(name, at, "IndexError", sum(f.cells), len(f.free))
for at in [27, 36, 9, 8, 0, 1, 7, 62, 63, 64, 55, 54, -1, -9, -30, -56, -64, 1000, -1000]:
    f = Field(at + 12345)
    trial("touches", lambda f, at: touches(f, at, 3), f, at)
    trial("first", lambda f, at: first(f, at, 4), f, at)
    trial("rays", lambda f, at: rays(f, at), f, at)
    for kind in range(4): trial("ways", lambda f, at: ways(f, at, kind), f, at)
    trial("moves", lambda f, at: moves(f, at), f, at)
    trial("guarded", lambda f, at: guarded(f, at), f, at)
    trial("grows", lambda f, at: grows(f, at), f, at)
    trial("writes", lambda f, at: writes(f, at), f, at)
# short loops with another short loop, appends, continue and break inside: they are written out
PATHS = [[1, -1], [16, -16, 1, -1], [17, 15], [33, 31, 18, 14, -14, -18, -31, -33]]
class Meadow:
    def __init__(self) -> None:
        self.cells: list[int] = [(k * 7 + k // 5) % 6 if 16 < k < 111 else 9 for k in range(128)]
        self.calls = 0
    def seen(self, a: int) -> int:
        self.calls += 1
        return self.cells[a] + self.calls % 3
    def steps(self, a: int, last: int, noisy: bool) -> list[int]:
        out: list[int] = []
        cells = self.cells
        for d in range(15, 18, 2):
            b = a + d
            if cells[b] & 1:
                if b % 16 == last:
                    out.append(7 << 21 | cells[b] << 16 | b)
                    if not noisy:
                        for kind in range(3, 6): out.append(kind << 21 | b)
                elif self.seen(b) > 4: break
                else: out.append(b)
            elif cells[b] == 4: continue
            out.append(-d)
        for d in PATHS[cells[a] & 3]:
            if d == last: continue
            b = a + d
            while cells[b] == 0:
                out.append(b)
                b += d
            for k in (1, 2):
                if cells[b] == k: out.append(k * 1000 + b)
            if cells[b] == 5: break
        else: out.append(-1)
        return out
meadow = Meadow()
steps_total = 0
for a in range(34, 94):
    for last in range(0, 16, 5):
        for noisy in (False, True):
            v = meadow.steps(a, last, noisy)
            steps_total = (steps_total * 31 + sum(v) + len(v)) % 1000003
    if a % 10 == 0: print(a, meadow.steps(a, 3, False), steps_total)
print(steps_total, meadow.calls)
try: meadow.steps(126, 1, True)
except IndexError: print("outside", meadow.calls)
