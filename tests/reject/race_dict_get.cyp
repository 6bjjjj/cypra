# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    d = {'a': ROWS[0]}
    d.get('a', [0]).append(1)
    print(t.join())
main()
