# error: spawned code uses the global variable 'CONF'
# the same with a struct that the helper changes where it lies
import threading, time
struct Conf:
    n: int = 0
    def up(self): self.n += 1
CONF = Conf()
def helper(): CONF.up()
def loop():
    for _ in range(3):
        time.sleep(0.001)
        helper()
def work() -> int: return CONF.n
helper()
th = threading.Thread(target=loop)
th.start()
t = spawn work()
th.join()
print(t.join())
