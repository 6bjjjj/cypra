# Statements that read fields of objects again after they have written others (cgen/early.rs): two variables may hold the same object, a field may
# be written after all, and a variable may get another object in the middle.
class Body:
    def __init__(self, x: float, m: float, n: int):
        self.x = x
        self.v = 0.0
        self.w = 1.0
        self.m = m
        self.n = n
    def show(self) -> str: return f"{self.x!r} {self.v!r} {self.w!r} {self.m!r} {self.n}"
class Heavy(Body):
    def __init__(self, x: float, m: float, n: int):
        super().__init__(x, m, n)
        self.g = m * 2.0
def bodies() -> list[Body]: return [Body(1.5 * i, 1.0 + i, i) for i in range(4)] + [Heavy(9.5, 3.0, 7)]
def show(bs: list[Body]) -> str: return " | ".join([b.show() for b in bs])
def pairs(bs: list[Body], dt: float):                          # also each with itself
    for i in range(len(bs)):
        a = bs[i]
        for b in bs:
            d = a.x - b.x
            a.v -= d * b.m * dt
            a.w -= d * b.m * dt
            b.v += d * a.m * dt
            b.w += d * a.m * dt
def written(bs: list[Body]):                                   # m changes in the row: every read has to look again
    for i in range(1, len(bs)):
        a, b = bs[i - 1], bs[i]
        a.v += b.m
        a.m *= 1.5
        b.m = a.m + b.m
        a.v += b.m * a.m
        a.w = a.v - a.m
def replaced(bs: list[Body]):
    for i in range(len(bs)):
        a = bs[i]
        a.v += a.m
        a = bs[(i + 1) % len(bs)]
        a.w += a.m
        a = bs[(i + 2) % len(bs)]
        a.v -= a.m
def counted(bs: list[Body]) -> int:
    k = 0
    for b in bs:
        for a in bs:
            a.n += b.n % 5 + 1
            a.x += b.n
            k = k * 3 % 1009 + a.n + b.n
            b.x -= a.n
    return k
def chosen(bs: list[Body]) -> float:                          # read only sometimes
    s = 0.0
    for i in range(len(bs)):
        a, b = bs[i], bs[-1 - i]
        a.v += 0.5
        s += b.m if a.v > 1.0 else a.w
        a.w = b.m / (i + 1) if i % 2 == 0 else b.x
        s -= b.m if i > 2 and b.m > 1.0 else 0.0
    return s
def deep(bs: list[Heavy]):
    for h in bs:
        for k in bs:
            h.v += k.g
            h.g += 0.25
            k.w += k.g * h.m
            k.x -= h.g * h.m
bs = bodies()
for f in (pairs, pairs): f(bs, 0.1)
print(show(bs))
written(bs)
print(show(bs))
replaced(bs)
print(show(bs))
print(counted(bs), show(bs))
print(repr(chosen(bs)), show(bs))
one = bs[2]
same = [one, one, bs[0]]
pairs(same, 0.3)
written(same)
replaced(same)
print(counted(same), repr(chosen(same)), show(same))
hs = [Heavy(1.0, 2.0, 1), Heavy(-1.0, 0.5, 2)]
hs.append(hs[0])
deep(hs)
print(show([h for h in hs]), [h.g for h in hs])
