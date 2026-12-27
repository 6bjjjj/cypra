# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    a, b = ROWS[0], [5]
    a, b = b, a
    b.append(1)
    print(t.join())
main()
