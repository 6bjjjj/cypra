# error: spawned code uses the global variable 'A'
import time
ITS: list[Iterator[int]] = []
def add(l: list[int]) -> int:
    l.append(1)
    return len(l)
def reg(l: list[int]): ITS.append((add(l) for i in range(1000000)))
A = [0]
B = A
reg(B)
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
