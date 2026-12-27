# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    def go(r: list[int]): r.append(1)
    for r in ROWS: go(r)
    print(t.join())
main()
