# error: spawned code uses the global variable 'CONF'
# must be refused: the module changes CONF after the task has started
import time
struct P:
    n: int
    xs: list[int]
CONF = P(0, [1])
def work() -> int:
    n = CONF.n
    time.sleep(0.3)
    return CONF.n - n
t = spawn work()
time.sleep(0.1)
CONF.n = 5
print("changed under the task by", t.join(), CONF.n)
