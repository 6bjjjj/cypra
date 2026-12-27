# error: spawned code uses the global variable 'GET'
import time
REG: list[Callable[[], None]] = []
def make():
    n = 0
    def get() -> int: return n
    def inc():
        nonlocal n
        n += 1
    REG.append(inc)
    return get
GET = make()
def work() -> int:
    n = GET()
    time.sleep(0.3)
    return GET() - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        REG[0]()
    print("changed under the task by", t.join())
main()
