# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    a, *rest = ROWS
    rest[0].append(1)
    print(t.join())
main()
