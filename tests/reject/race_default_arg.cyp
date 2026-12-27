# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def grow(rows: list[list[int]] = ROWS): rows[0].append(1)
def main():
    t = spawn work()
    grow()
    print(t.join())
main()
