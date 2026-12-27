# error: spawned code uses the global variable 'A'
# must be refused: next(g) changes the list that A is, and the task reads A
import time
def gen():
    l = [0]
    while True:
        yield l
        l.append(1)
g = gen()
A = next(g)
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000): next(g)
    print("changed under the task by", t.join())
main()
