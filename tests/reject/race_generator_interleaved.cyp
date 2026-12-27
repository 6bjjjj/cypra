# error: spawned code uses the global variable 'A'
import time
B = [2]
Q = [1]
G: list[int]
def gen(n: int):
    global G
    if n == 0:
        G = B
        yield 1
    else:
        G = Q
        yield 1
        G.append(1)
def go():
    a = gen(1)
    b = gen(0)
    next(a)
    next(b)
    for x in a: pass
A = B
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        go()
    print("changed under the task by", t.join())
main()
