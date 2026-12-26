# EXPECTED: compile error: data race
# ACTUAL:   compiles; prints e.g. 820340 instead of 3000000: a closure in a parallel loop rebinds a captured variable
def main():
    n = 0
    def inc():
        nonlocal n
        n += 1
    parallel for i in range(3000000):
        inc()
    print(n, "expected 3000000")
main()
