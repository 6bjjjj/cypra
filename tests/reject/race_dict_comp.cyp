# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    d = {len(r): r for r in ROWS}
    d[1].append(3)
    print(t.join())
main()
