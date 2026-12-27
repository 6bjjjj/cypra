# error: spawned code uses the global variable 'LAST'
import time
class Clock:
    ticks: list[int]
    def __init__(self): self.ticks = [0]
    def parts(self):
        last = 0
        def get() -> int: return last
        def tick():
            nonlocal last
            last += 1
        return get, tick
LAST, TICK = Clock().parts()
def work() -> int:
    n = LAST()
    time.sleep(0.3)
    return LAST() - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        TICK()
    print("changed under the task by", t.join())
main()
