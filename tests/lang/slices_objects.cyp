class Row:
    xs: list[int]
    def __getitem__(self, k):
        if isinstance(k, slice):
            return [self.xs[i] for i in range(*k.indices(len(self.xs)))]
        else: return self.xs[k]
    def __setitem__(self, k: slice, v: int):
        a, b, step = k.indices(len(self.xs))
        for i in range(a, b, step): self.xs[i] = v
r = Row(list(range(10)))
print(r[2:5], r[::-3], r[-3:], r[4], r[20:], r[5:1:-1], r[:-20])
r[1:4] = 0
r[::4] = 7
print(r.xs)
class M:
    n: int
    def __getitem__(self, k: (slice, int)) -> str: return f"{k[0].start} {k[0].stop} {k[0].step} | {k[1]}"
print(M(1)[1:, 2], M(1)[:, 0])
xs = [1, 2, 3]
k = 0
print(xs[:k or None], xs[k or None:2])
