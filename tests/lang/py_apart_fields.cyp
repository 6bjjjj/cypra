# Lists that objects and global variables hold: two of them may be one list, a round may put another list in their place, and functions reach them, too.
from typing import Optional

shared: list[float] = [0.5] * 200
other: list[float] = [1.5] * 200


class Net:
    def __init__(self, n: int, m: int):
        self.n = n
        self.m = m
        self.out = [float(j % 7) for j in range(m + 1)]
        self.bias = [float(j % 5) * 0.5 for j in range(m + 1)]
        self.w = [[float((i * 7 + j * 5) % 11) * 0.25 - 1.0 for j in range(m)] for i in range(n)]
        self.next: Optional[Net] = None

    def forward(self) -> None:
        for j in range(self.m):
            s = self.bias[j]
            for k in range(self.n):
                s = s * 0.5 + self.w[k][j]
            self.out[j] = s

    def weighted(self, x: list[float]) -> None:
        for j in range(self.m):
            s = 0.0
            for k in range(self.n):
                s += x[k] * self.w[k][j]
            self.out[j] = s * 0.125

    def shifted(self) -> None:
        for j in range(self.m):
            s = self.out[j + 1]
            for k in range(self.n):
                s = s * 0.5 + self.w[k][j]
            self.out[j] = s

    def in_place(self) -> None:
        for j in range(self.m):
            for k in range(self.n):
                self.out[j] += self.bias[k] * self.w[k][j]

    def replaced(self) -> None:
        for j in range(self.m):
            s = 0.0
            for k in range(self.n):
                s = s * 0.5 + self.w[k][j]
            self.out[j] = s
            if j == 5:
                self.out = self.bias

    def total(self) -> float:
        t = 0.0
        for x in self.out:
            t += x
        return t

    def by_total(self) -> None:
        for j in range(self.m):
            s = 0.0
            for k in range(self.n):
                t = self.total()
                s += t * self.w[k][j]
            self.out[j] = s * 0.0001


def to_global(w: list[list[float]], x: list[float], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s += x[k] * w[k][j]
        shared[j] = s * 0.125


def global_to_global(w: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s += other[k] * w[k][j]
        shared[j] = s * 0.125


def two_objects(p: Net, q: Net) -> None:
    for j in range(p.m):
        s = 0.0
        for k in range(p.n):
            s += q.out[k] * p.w[k][j]
        p.out[j] = s * 0.125


def two_stores(p: Net, q: Net) -> None:
    for j in range(p.m):
        s = 0.0
        for k in range(p.n):
            s = s * 0.5 + p.w[k][j]
        p.out[j] = s
        q.out[j + 1] = s + 1.0


def show(name: str, x: list[float]) -> None:
    print(name, len(x), " ".join(str(v) for v in x))


def main() -> None:
    global other
    for m, n in ((9, 8), (70, 40), (150, 40)):
        for same in (False, True):
            p, q = Net(n, m), Net(n, m)
            if same:
                p.bias = p.out
                q.out = p.out
                other = shared
            p.forward()
            show("forward", p.out)
            p.weighted(p.bias)
            p.weighted(q.out)
            show("weighted", p.out)
            p.shifted()
            show("shifted", p.out)
            if m < 100 and not same:
                p.in_place()
                show("in place", p.out)
            two_objects(p, q)
            two_objects(p, p)
            show("two objects", p.out)
            two_stores(p, q)
            show("two stores", q.out)
            p.by_total()
            show("total", p.out)
            to_global(p.w, p.bias, m, n)
            to_global(p.w, shared, m, n)
            global_to_global(p.w, m, n)
            show("global", shared)
            p.replaced()
            show("replaced", p.out)
        other = [1.5] * 200


main()
