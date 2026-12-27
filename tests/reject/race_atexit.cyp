# error: spawned code uses the global variable 'ROWS'
import atexit
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def last(): ROWS[0].append(1)
atexit.register(last)
t = spawn work()
print(1)
