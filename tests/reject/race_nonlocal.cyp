# error: spawned code uses the global variable 'ROWS'
# a nested function gives the variable of the outer one another value: a list of ROWS
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    cur = [0]
    def take():
        nonlocal cur
        cur = ROWS[0]
    take()
    t = spawn work()
    cur.append(5)
    print(t.join())
main()
