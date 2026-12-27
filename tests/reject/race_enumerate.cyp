# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    for k, r in enumerate(ROWS): r.append(k)
    print(t.join())
main()
