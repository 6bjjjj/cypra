# error: spawned code uses the global variable 'A'
import time
A = [1]
G: list[list[list[int]]] = []
def keep(q: list[list[int]]): G.append(q)
def add(p: list[int]): G[0].append(p)
def poke(q: list[list[int]]): q[0].append(1)
def run(q: list[list[int]]):
    keep(q)
    add(A)
    for k in range(1000): poke(q)
E: list[list[int]] = []
def work() -> int:
    n = len(A)
    time.sleep(0.3)
    return len(A) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000):
        if i == 0: run(E.copy())
    print("changed under the task by", t.join())
main()
