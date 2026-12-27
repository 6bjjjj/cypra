# error: spawned code uses the global variable 'A'
import time
B = [2]
Q = [1]
G: list[int]
def set_it(n: int, f: Callable[[], None]):
    global G
    if n == 0: G = B
    else:
        G = Q
        f()
        G.append(1)
def other(): set_it(0, nothing)
def nothing(): pass
A = B
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        set_it(1, other)
    print("changed under the task by", t.join())
main()
