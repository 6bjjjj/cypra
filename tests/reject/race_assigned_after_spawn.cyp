# error: spawned code uses the global variable 'X'
# must be refused: X is assigned while the task may read it
import time
def work() -> int:
    n = 0
    while n == 0:
        try: n = X
        except NameError: n = 0
    return n
t = spawn work()
time.sleep(0.1)
X = 5
print(t.join())
