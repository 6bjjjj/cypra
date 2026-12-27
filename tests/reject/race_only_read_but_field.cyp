# error: spawned code uses the global variable 'G'
# must be refused: G is only looked into, but it is a field of an object that changes
import time
class B:
    xs: list[int]
    def __init__(self): self.xs = [1]
BS = [B()]
G = BS[0].xs
def work() -> int:
    n = len(G)
    time.sleep(0.3)
    return len(G) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for b in BS: b.xs.append(2)
    print("changed under the task by", t.join())
main()
