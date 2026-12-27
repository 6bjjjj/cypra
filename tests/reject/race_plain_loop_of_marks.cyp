# error: spawned code uses the global variable 'A'
import time
class E(Exception):
    d: list[int]
    def __init__(self, d: list[int]): self.d = d
H: list[list[int]] = []
def gen():
    while True:
        try: yield 1
        except E as x: H.append(x.d)
A = [0]
B = A
g = gen()
next(g)
g.throw(E(B))
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000): H[0].append(1)
    print("changed under the task by", t.join())
main()
