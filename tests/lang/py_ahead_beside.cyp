# Rows of some hundred objects that each have a list, many of them: the lists of later rounds are fetched ahead (beside() in quiet.rs). The rows and
# the lists change while the loops run, some objects are missing and some lists are empty.
class Cell:
    def __init__(self):
        self.alive = False
        self.next_state = False
        self.weight = 0
        self.near: list[Cell] = []

    def look(self):
        n = 0
        for c in self.near:
            if c.alive: n += 1
        self.next_state = n == 2 or n == 3 if self.alive else n == 3

W, H = 400, 200

def build() -> list[list[Cell]]:
    rows = [[Cell() for _ in range(W)] for _ in range(H)]
    seed = 42
    for y in range(H):
        for x in range(W):
            seed = (seed * 1103515245 + 12345) % 2147483648
            c = rows[y][x]
            c.alive = seed // 65536 % 3 == 0
            c.weight = seed % 1000
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    if (dx != 0 or dy != 0) and (x * 7 + y) % 11 != 0: c.near.append(rows[(y + dy) % H][(x + dx) % W])
    return rows

def step(rows: list[list[Cell]]):
    for row in rows:
        for c in row: c.look()
    for row in rows:
        for c in row: c.alive = c.next_state

def alive(rows: list[list[Cell]]) -> int: return sum(1 for row in rows for c in row if c.alive)

def weights(rows: list[list[Cell]]) -> int:
    total = 0
    for row in rows:
        for i, c in enumerate(row):
            for other in c.near: total += other.weight * (i % 3)
    return total

def some(rows: list[list[Cell | None]]) -> int:
    total = 0
    for row in rows:
        for c in row:
            if c is None: continue
            for other in c.near: total += other.weight
    return total

def walk(rows: list[list[Cell]]):                    # a generator: its loops stop in the middle
    for row in rows:
        for c in row:
            s = 0
            for other in c.near: s += other.weight
            if s % 97 == 0: yield s

def shrink(row: list[Cell]) -> int:                  # the row loses its end while it is walked
    total = 0
    for c in row:
        for other in c.near: total += other.weight
        if len(row) > 250: row.pop()
    return total

def swap(row: list[Cell], fresh: list[Cell]) -> int: # lists that become empty or new, objects that are replaced
    total = 0
    for i, c in enumerate(row):
        for other in c.near: total += other.weight
        if i + 48 < len(row) and i % 5 == 0: row[i + 48].near = []
        if i + 47 < len(row) and i % 7 == 0: row[i + 47] = fresh[i]
        if i + 30 < len(row) and i % 3 == 0: row[i + 30].near.clear()
        if i % 4 == 0: c.near.append(c)
    return total

def find(row: list[Cell], limit: int) -> int:
    total = 0
    for i, c in enumerate(row):
        for other in c.near:
            total += other.weight
            if total > limit: raise ValueError(f"{i} {total}")
    return total

def main():
    rows = build()
    print(alive(rows), weights(rows))
    for _ in range(12): step(rows)
    print(alive(rows), weights(rows))
    holes: list[list[Cell | None]] = [[None if (x + y) % 5 == 0 else c for x, c in enumerate(row)] for y, row in enumerate(rows)]
    print(some(holes))
    found = [s for s in walk(rows)]
    print(len(found), sum(found))
    g = walk(rows)
    print(next(g), next(g))
    for row in rows[20:24]: print(shrink(row), len(row))
    for k in range(30, 34): print(swap(rows[k], [Cell() for _ in range(W)]), sum(len(c.near) for c in rows[k]))
    for limit in (1000, 500000, 10**9):
        try: print(find(rows[50], limit))
        except ValueError as e: print("stopped", e)
    print(shrink([]), swap([], []), weights([[]]), some([[], [None] * 300]))
    print(alive(rows), weights(rows))

main()
