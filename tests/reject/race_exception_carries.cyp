# error: spawned code uses the global variable 'H'
# must be refused: H[0] is G, an exception brought it there
import time
class E(Exception):
    data: list[int]
    def __init__(self, d: list[int]):
        self.data = d
G = [0]
def boom(): raise E(G)
def get() -> list[int]:
    try:
        boom()
    except E as x:
        return x.data
    return [1]
H = [get()]
def work() -> int:
    n = len(H[0])
    time.sleep(0.3)
    return len(H[0]) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    G.append(1)
    print("changed under the task by", t.join())
main()
