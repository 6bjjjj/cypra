# error: spawned code uses the global variable 'twice'
import time
CNT: list[Callable[[], None]] = []
def counted(f):
    calls = 0
    def reset():
        nonlocal calls
        calls += 1
    CNT.append(reset)
    def w(x: int) -> int: return f(x) + calls
    return w
@counted
def twice(x: int) -> int: return 2 * x
def work() -> int:
    n = twice(3)
    time.sleep(0.3)
    return twice(3) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        CNT[0]()
    print("changed under the task by", t.join())
main()
