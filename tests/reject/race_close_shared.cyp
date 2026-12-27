# error: data race
def g(xs: list[int]):
    try:
        while True: yield 1
    finally: xs[0] += 1
def main():
    it = g([0])
    next(it)
    parallel for i in range(1000): it.close()
main()
