# error: spawned code uses the global variable 'ROWS'
# the same with next()
ROWS = [[1], [2]]
def grow(rows: list[list[int]]):
    for r in rows:
        r.append(1)
        yield 0
def work() -> int: return sum(len(r) for r in ROWS)
g = grow(ROWS)
t = spawn work()
next(g)
print(t.join())
