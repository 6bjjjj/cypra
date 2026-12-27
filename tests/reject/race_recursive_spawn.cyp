# error: spawned code uses the global variable 'CONF'
# the inner call of the function has started a task that reads CONF, and the outer one changes it
struct Conf:
    n: int = 0
CONF = Conf()
def work() -> int: return CONF.n
def f(k: int) -> int:
    n = 0
    if k > 0:
        n = f(k - 1)
        CONF.n += 1
    t = spawn work()
    return n + t.join()
print(f(3))
