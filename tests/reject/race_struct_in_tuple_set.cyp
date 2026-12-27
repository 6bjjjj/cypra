# error: spawned code uses the global variable 'PAIR'
# must be refused: main changes PAIR[0].n where it lies
import time
struct P:
    n: int
    xs: list[int]
PAIR = (P(0, [1]), 1)
def work() -> int:
    n = PAIR[0].n
    time.sleep(0.3)
    return PAIR[0].n - n
def main():
    t = spawn work()
    time.sleep(0.1)
    PAIR[0].n = 5
    print("changed under the task by", t.join(), PAIR[0].n)
main()
