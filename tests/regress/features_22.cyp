# EXPECTED: compile error
# ACTUAL:   compiles; 1319705 instead of 1500001: spawned code calls a function value that uses a mutable global [FIXED in the 12:43 compiler]
cnt = [0]
def f():
    for i in range(300000): cnt.append(1)
def call(g: fn() -> None): g()
def main():
    ts = [spawn call(f) for _ in range(4)]
    for i in range(300000): cnt.append(2)
    for t in ts: t.join()
    junk = [[i] * 50 for i in range(20000)]
    print(len(cnt), "expected", 5 * 300000 + 1, len(junk))
main()
