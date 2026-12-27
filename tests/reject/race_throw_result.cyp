# error: data race
class C:
    n: int = 0
def g(c: C):
    while True:
        try: yield c
        except ValueError: pass
def main():
    c = C()
    parallel for i in range(1000):
        it = g(c)
        next(it)
        it.throw(ValueError("a")).n += 1
main()
