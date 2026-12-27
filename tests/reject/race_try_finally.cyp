# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    r = [0]
    try: r = ROWS[0]
    finally: r.append(1)
    print(t.join())
main()
