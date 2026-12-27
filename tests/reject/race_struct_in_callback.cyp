# error: spawned code uses the global variable 'CONF'
# a function value changes it
struct Conf:
    n: int = 0
CONF = Conf()
def change(): CONF.n += 1
def run(f): f()
def work() -> int: return CONF.n
def main():
    t = spawn work()
    for g in [change]: run(g)
    print(t.join())
main()
