# error: spawned code uses the global variable 'G'
# must be refused: G is only looked into, but it is H, and pick() gives H to a change
import time
H = [1]
G = H
def pick() -> list[int]: return H
def work() -> int:
    n = len(G)
    time.sleep(0.3)
    return len(G) - n
def main():
    t = spawn work()
    time.sleep(0.1)
    for i in range(1000): pick().append(2)
    print("changed under the task by", t.join())
main()
