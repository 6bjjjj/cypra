# EXPECTED: compile error
# ACTUAL:   compiles; lost updates: the parallel loop variable is reassigned or reused by an inner for
def main():
    out = [0] * 10
    parallel for i in range(3000000):
        i = 0
        out[i] += 1
    print(out[0], "expected 3000000")
    out2 = [0] * 10
    parallel for i in range(300000):
        for i in range(10):
            out2[i] += 1
    print(out2[0], "expected 300000")
main()
