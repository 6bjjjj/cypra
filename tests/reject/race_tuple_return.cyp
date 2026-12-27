# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def both() -> tuple[int, list[int]]: return 1, ROWS[0]
def main():
    t = spawn work()
    n, r = both()
    r.append(1)
    print(t.join())
main()
