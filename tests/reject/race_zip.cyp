# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    for r, k in zip(ROWS, range(2)): r.append(k)
    print(t.join())
main()
