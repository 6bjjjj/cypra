# error: spawned code uses the global variable 'GET'
import time
class K:
    f: Callable[[], None]
    def __init__(self, f: Callable[[], None]): self.f = f
def make():
    n = [0]
    m = 5
    def get() -> int: return m
    def inc():
        nonlocal m
        m += 1
    return get, K(inc)
GET, KK = make()
def work() -> int:
    n = GET()
    time.sleep(0.3)
    return GET() - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        KK.f()
    print("changed under the task by", t.join())
main()
