# error: spawned code uses the global variable 'GET'
import time
def make():
    n = 0
    def get() -> int: return n
    def inc():
        nonlocal n
        n += 1
    return get, inc
GET, INC = make()
def work() -> int:
    n = GET()
    time.sleep(0.3)
    return GET() - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        INC()
    print("changed under the task by", t.join())
main()
