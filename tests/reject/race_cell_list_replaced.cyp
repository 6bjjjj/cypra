# error: spawned code uses the global variable 'GET'
import time
REG: list[Callable[[], None]] = []
def make():
    xs = [1]
    def get() -> int: return len(xs)
    def inc():
        nonlocal xs
        xs = xs + [1]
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
