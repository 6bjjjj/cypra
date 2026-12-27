# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    r = ROWS[0] if len(ROWS) > 1 else [1]
    r.append(1)
    print(t.join())
main()
