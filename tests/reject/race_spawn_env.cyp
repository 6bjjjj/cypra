# error: data race
class C:
    n: int = 0
def make(c: C):
    c.n += 1
    def work() -> int: return 1
    return work
def f(c: C):
    t = spawn make(c)()
    t.join()
def main():
    c = C()
    parallel for i in range(200): f(c)
main()
