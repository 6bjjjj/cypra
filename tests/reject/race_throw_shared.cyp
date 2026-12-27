# error: data race
def g():
    n = 0
    while True:
        try: yield n
        except ValueError: n += 1
def main():
    it = g()
    next(it)
    parallel for i in range(1000): it.throw(ValueError("a"))
main()
