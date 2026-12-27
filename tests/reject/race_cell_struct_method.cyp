# error: spawned code uses the global variable 'GET'
import time
struct S:
    n: int
    def bump(self): self.n += 1
REG: list[Callable[[], None]] = []
def make():
    s = S(1)
    def get() -> int: return s.n
    def inc(): s.bump()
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
