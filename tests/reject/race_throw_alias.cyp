# error: spawned code uses the global variable 'A'
import time
class E(Exception):
    d: list[int]
    def __init__(self, d: list[int]): self.d = d
def gen():
    while True:
        try: yield 1
        except E as x: x.d.append(1)
A = [0]
B = A
g = gen()
next(g)
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        g.throw(E(B))
    print("changed under the task by", t.join())
main()
