# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class A:
    rows = ROWS
def main():
    t = spawn work()
    A.rows[0].append(1)
    print(t.join())
main()
