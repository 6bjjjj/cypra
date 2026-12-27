# error: spawned code uses the global variable 'ROWS'
# the generator is made before the task starts, and changes the lists in ROWS when it goes on
ROWS = [[1], [2]]
def grow(rows: list[list[int]]):
    for r in rows:
        r.append(1)
        yield 0
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    g = grow(ROWS)
    t = spawn work()
    for _ in g: pass
    print(t.join())
main()
