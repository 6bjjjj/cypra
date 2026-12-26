# Methods and functions that change several things at once: each of them has to be allowed.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
class P:
    v: int
    near: list[int]
    tag: str
    def __init__(self, v: int):
        self.v = v
        self.near = []
        self.tag = "x"
    def push(self, k: int):
        self.v += k
        self.near.append(k)
    def renew(self, k: int):
        self.v = k
        self.near = [k, k + 1]
    def label(self, k: int):
        self.v = k
        self.tag = f"t{k}"
    def plain(self, k: int): self.v = self.v * 3 + k
def touch(p: P, q: P, k: int):
    p.v += k
    q.v += k * 2
def fill(xs: list[int], ys: list[int], i: int, k: int):
    xs[i] = k
    ys[0] += k
def main():
    n = 60
    ps = [P(i) for i in range(n)]
    qs = [P(i * 2) for i in range(n)]
    for p in ps: p.push(work(p.v))
    print([p.v for p in ps][:9], [p.near for p in ps][:9])
    for i in range(n): ps[i].renew(work(i))
    for p in ps[:3]: p.near.append(-1)
    print([p.near for p in ps][:9])
    for i, p in enumerate(ps): p.label(work(i))
    print([p.tag for p in ps][:9])
    for i in range(n): touch(ps[i], qs[3], work(i))
    print([p.v for p in ps][:9], qs[3].v)
    for i in range(n): touch(ps[i], qs[i], work(i))
    print([p.v for p in ps][:9], [q.v for q in qs][:9])
    for i in range(n): touch(ps[i], ps[(i * 7) % n], work(i))
    print([p.v for p in ps])
    for i in range(n): touch(ps[i], ps[n - 1 - i], work(i))
    print([p.v for p in ps])
    for p in ps: p.plain(work(p.v))
    print([p.v for p in ps][:9])
    xs, ys = [0] * n, [0] * n
    for i in range(n): fill(xs, ys, i, work(i))
    print(xs[:9], ys[0])
    fill(xs, xs, 5, 7)
    for i in range(n): fill(xs, xs, i, work(i))
    print(xs[:9])
main()
