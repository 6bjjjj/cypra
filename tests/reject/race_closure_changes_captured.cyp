# error: spawned code uses the global variable 'A'
# must be refused: F() changes the list that A is, and the task reads A
import time
def make():
    l = [0]
    def add(): l.append(1)
    return (l, add)
A, F = make()
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000): F()
    print("changed under the task by", t.join())
main()
