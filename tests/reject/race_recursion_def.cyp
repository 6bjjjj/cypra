# error: spawned code uses the global variable 'B'
import time
A = [1]
B = [2]
G: list[int]
def f(n: int):
    global G
    if n == 0:
        G = B
    else:
        G = A
        f(0)
        G.append(1)
def work() -> int:
    n = len(B)
    time.sleep(0.3)
    return len(B) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000): f(1)
    print("changed under the task by", t.join())
main()
