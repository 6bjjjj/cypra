# error: spawned code uses the global variable 'ROWS'
from itertools import chain
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    for r in chain(ROWS, [[5]]): r.append(1)
    print(t.join())
main()
