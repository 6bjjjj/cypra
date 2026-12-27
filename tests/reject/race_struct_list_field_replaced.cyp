# error: spawned code uses the global variable 'CONF'
# must be refused: main replaces the list in CONF while the task reads it
struct P:
    n: int
    xs: list[int]
CONF = P(0, [1, 2, 3])
def work() -> int:
    s = 0
    for i in range(3000000): s += CONF.xs[len(CONF.xs) - 1]
    return s
def main():
    t = spawn work()
    for i in range(300000): CONF.xs = [i] * (i % 50 + 1)
    print(t.join() == 9000000)
main()
