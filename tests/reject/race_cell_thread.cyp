# error: spawned code uses the global variable 'GET'
import time
import threading
def make():
    n = 0
    def get() -> int: return n
    def inc():
        nonlocal n
        time.sleep(0.2)
        for k in range(1000): n += 1
    th = threading.Thread(target=inc)
    th.start()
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
        time.sleep(0.0001)
    print("changed under the task by", t.join())
main()
