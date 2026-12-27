# error: spawned code uses the global variable 'ROWS'
from functools import partial
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def add(r: list[int], k: int): r.append(k)
def main():
    t = spawn work()
    f = partial(add, ROWS[0])
    f(3)
    print(t.join())
main()
