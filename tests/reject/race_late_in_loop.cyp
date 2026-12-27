# error: spawned code uses the global variable 'CONF'
# in the second round of the loop the task of the first one may still be running
struct Conf:
    n: int = 0
CONF = Conf()
def work() -> int: return CONF.n
def main():
    ts: list[Task[int]] = []
    for k in range(3):
        CONF.n = k
        ts.append(spawn work())
    print([t.join() for t in ts])
main()
