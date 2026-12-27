# error: spawned code uses the global variable 'A'
import time
GENS: list[Iterator[int]] = []
def count(l: list[int]):
    while True:
        l.append(1)
        yield len(l)
def mk() -> list[int]:
    l = [0]
    GENS.append(count(l))
    return l
A = mk()
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        next(GENS[0])
    print("changed under the task by", t.join())
main()
