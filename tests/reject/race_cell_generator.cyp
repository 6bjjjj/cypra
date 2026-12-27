# error: spawned code uses the global variable 'GET'
import time
REG: list[Iterator[int]] = []
def make():
    n = 0
    def get() -> int: return n
    def inc():
        nonlocal n
        while True:
            n += 1
            yield n
    REG.append(inc())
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
        next(REG[0])
    print("changed under the task by", t.join())
main()
