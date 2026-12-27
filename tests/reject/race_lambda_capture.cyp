# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    r = ROWS[0]
    f = lambda k: r.append(k)
    f(2)
    print(t.join())
main()
