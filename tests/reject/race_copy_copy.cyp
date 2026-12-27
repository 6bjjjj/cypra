# error: spawned code uses the global variable 'ROWS'
import copy
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    xs = copy.copy(ROWS)
    xs[0].append(1)
    print(t.join())
main()
