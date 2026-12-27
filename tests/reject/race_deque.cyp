# error: spawned code uses the global variable 'ROWS'
from collections import deque
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    d = deque(ROWS)
    d.popleft().append(1)
    print(t.join())
main()
