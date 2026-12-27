# error: spawned code uses the global variable 'ROWS'
# the helper runs once before the task, and later in a thread of `threading`, while the task reads ROWS
import threading, time
ROWS = [[1], [2]]
FIRST = [ROWS[0]]
def helper():
    for r in FIRST: r.append(1)
def loop():
    for _ in range(3):
        time.sleep(0.001)
        helper()
def work() -> int: return sum(len(r) for r in ROWS)
helper()
th = threading.Thread(target=loop)
th.start()
t = spawn work()
th.join()
print(t.join())
