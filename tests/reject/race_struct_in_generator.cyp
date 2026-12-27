# error: spawned code uses the global variable 'CONF'
# a generator that goes on after the task has started changes it
struct Conf:
    n: int = 0
CONF = Conf()
def steps():
    while True:
        yield 1
        CONF.n += 1
def work() -> int: return CONF.n
def main():
    g = steps()
    next(g)
    t = spawn work()
    next(g)
    print(t.join())
main()
