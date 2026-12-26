# Loops that run on all cores by themselves, in programs that have threads of their own.
def work(n: int) -> int:
    t = 0
    for k in range(300): t += (n * k) % 7
    return t
def table(n: int, k: int) -> list[int]:
    xs = [0] * n
    for i in range(n): xs[i] = work(i + k)
    return xs
def names(n: int) -> list[str]:
    out: list[str] = []
    for i in range(n): out.append(f"{i}:{work(i)}")
    return out
def total(n: int, k: int) -> int:
    t = 0
    for i in range(n): t += work(i * k)
    return t
def fails(n: int, at: int) -> int:
    t = 0
    for i in range(n):
        if i == at: raise ValueError(f"round {i}")
        t += work(i)
    return t
def feed(ch: Channel[list[int]], n: int):
    for i in range(n): ch.send(table(50, i))
    ch.close()
def main():
    # several threads want to share out their loops at the same time: one of them can, the others do them alone
    for r in range(5):
        ts = [spawn total(200, k) for k in range(1, 7)]
        mine = [total(200, k) for k in range(1, 7)]
        print(r, [t.join() for t in ts] == mine, sum(mine))
    a, b = spawn table(300, 1), spawn names(300)
    x, y = table(300, 1), names(300)
    print(a.join() == x, b.join() == y, sum(x), y[299])
    bad = [spawn fails(200, 150 + k) for k in range(3)]
    for t in bad:
        try: print(t.join())
        except ValueError as e: print("caught", e)
    try: print(fails(200, 190))
    except ValueError as e: print("caught", e)
    ch = Channel[list[int]](3)
    f = spawn feed(ch, 20)
    s = 0
    for v in ch: s += sum(v) + total(20, 3)
    f.join()
    print(s)
    # loops inside of a parallel loop stay on the core of their iteration
    out = [0] * 40
    parallel for i in range(40): out[i] = sum(table(20, i)) + total(30, i)
    print(sum(out), out[39])
    print(sum(parallel [total(40, i) for i in range(30)]))
    # and a loop that is shared out calls functions with parallel loops
    print([sum(parallel [work(i + j) for j in range(20)]) for i in range(10)])
    print([len(names(i)) + total(10, i) for i in range(20)])
main()
