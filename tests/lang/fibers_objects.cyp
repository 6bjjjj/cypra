import threading, time
# every thread keeps objects only on its own stack while others allocate
def deep(n: int, words: list[str]) -> int:
    mine = [f"{n}:{w}" for w in words]
    if n == 0:
        time.sleep(0.001)
        return sum(len(w) for w in mine)
    k = deep(n - 1, mine[:3])
    return k + sum(len(w) for w in mine)
out: dict[int, int] = {}
def work(i: int):
    total = 0
    for r in range(5):
        total += deep(20, [f"w{i}", "x" * i, str(r)])
        time.sleep(0)
    out[i] = total
ts = [threading.Thread(target=work, args=(i,)) for i in range(40)]
for t in ts: t.start()
for t in ts: t.join()
print(len(out), sum(out.values()), out[0], out[39])
