# error: spawned code uses the global variable 'A'
import time
class Box:
    xs: list[int]
    def __init__(self, xs: list[int]): self.xs = xs
    def __iter__(self):
        while True:
            self.xs.append(1)
            yield len(self.xs)
ITS: list[Iterator[int]] = []
def reg(b: Box): ITS.append(iter(b))
A = [0]
b1 = Box(A)
reg(b1)
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        next(ITS[0])
    print("changed under the task by", t.join())
main()
