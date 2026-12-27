# error: spawned code uses the global variable 'ROWS'
# the function for the exit of the program calls a helper that ran before the task, too
import atexit
ROWS = [[1], [2]]
FIRST = [ROWS[0]]
def helper():
    for r in FIRST: r.append(1)
def last(): helper()
def work() -> int: return sum(len(r) for r in ROWS)
helper()
atexit.register(last)
t = spawn work()
print(1)
