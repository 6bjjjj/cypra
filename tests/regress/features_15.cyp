# EXPECTED: compile error (spawned code touches a mutable global)
# ACTUAL:   compiles: only reads of globals are noticed, not assignments; the global then points into the heap of a finished thread
x: list[str] = []
def f():
    global x
    x = [f"item{i}" for i in range(1000)]
def g(k: int) -> int:
    junk = [f"junk{i}-{k}" for i in range(100000)]
    return len(junk)
def main():
    (spawn f()).join()
    n = 0
    for k in range(16): n += (spawn g(k)).join()
    bad = 0
    for i in range(len(x)):
        if x[i] != f"item{i}": bad += 1
    print("length", len(x), "expected 1000; wrong elements:", bad, n)
main()
