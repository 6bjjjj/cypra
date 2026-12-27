# error: spawned code uses the global variable 'A'
import time
A = [0]
L = [A]
def pick(i: int) -> list[int]:
    if i > 5: raise StopIteration()
    return L[0]
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        x = list(pick(i) for i in range(1))
        x[0].append(1)
    print("changed under the task by", t.join())
main()
