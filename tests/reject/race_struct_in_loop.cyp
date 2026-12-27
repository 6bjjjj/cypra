# error: spawned code uses the global variable 'CONF'
# the second round changes it while the task of the first round may run
struct Conf:
    n: int = 0
CONF = Conf()
def work() -> int: return CONF.n
def main():
    ts = []
    for i in range(3):
        CONF.n = i
        ts.append(spawn work())
    print([t.join() for t in ts])
main()
