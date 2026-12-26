# Pieces of a text as keys in loops on several cores, in tasks, and in results that go from thread to thread
import gc
def make(n: int, seed: int) -> str:
    out = []
    for _ in range(n):
        seed = (seed * 3877 + 29573) % 139968
        out.append("ACGT"[seed * 4 // 139968])
    return "".join(out)
def count(text: str, lo: int, hi: int, k: int) -> dict[str, int]:
    d: dict[str, int] = {}
    for i in range(lo, hi):
        piece = text[i:i + k]
        d[piece] = d.get(piece, 0) + 1
    return d
def seen(text: str, lo: int, k: int) -> list[str]:
    s: set[str] = set()
    for i in range(lo, lo + 50): s.add(text[i:i + k])
    return sorted(s)
def task(text: str, k: int) -> dict[str, int]:
    d = count(text, 0, 500, k)
    text = ""
    gc.collect()
    return d
def main():
    text = make(4000, 42)
    texts = [make(300 + i, i) for i in range(40)]
    want = count(text, 0, 3000, 20)
    for k in 16, 20, 33, 70:
        rs = parallel [count(text, i * 10, i * 10 + 400, k) for i in range(60)]
        w = [make(50, i) for i in range(200)]
        print(k, len(w), sum([len(r) for r in rs]), sum([sum(r.values()) for r in rs]), sorted(rs[7])[:2], sorted(rs[59])[-1])
        print(all([count(text, i * 10, i * 10 + 400, k) == rs[i] for i in range(60)]))
        n = 0
        parallel for i in range(3000):
            piece = text[i:i + 20]
            n += want[piece] + (1 if text[i + 1:i + 21] in want else 0)
        print(n)
        ss = [seen(t, 5, k) for t in texts]
        ps = parallel [seen(t, 5, k) for t in texts]
        print(ss == ps, len(ss))
    ts = [spawn task(text, 16 + i) for i in range(6)]
    ds = [t.join() for t in ts]
    gc.collect()
    print([len(d) for d in ds], [max(d) for d in ds][:2], ds[2] == count(text, 0, 500, 18))
    total = [0] * 500
    for i in range(500):
        d: dict[str, int] = {}
        for j in range(20): d[text[i + j % 5:i + j % 5 + 18]] = j
        total[i] = len(d) + d[text[i:i + 18]]
    print(sum(total))
main()
