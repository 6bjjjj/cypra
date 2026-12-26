# EXPECTED: compile error
# ACTUAL:   compiles; the dict is corrupted, the program hangs: d[i] = v on a dict is accepted like a list element
def main():
    d: dict[int, int] = {}
    parallel for i in range(300000):
        d[i] = i
    print(len(d), "expected 300000", sum(1 for i in range(300000) if d.get(i, -1) == i))
main()
