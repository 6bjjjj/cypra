# A struct that a property, an index or a method hands out is the one that lies in the object: a change behind it changes that one, the method runs once, no setter runs,
# and everything is evaluated in Python's order. The expected output is that of CPython, where S, M and Pair are dataclasses.
log: list[str] = []
def at(k: str, i: int) -> int:
    log.append(k)
    return i
struct S:
    x: int
    y: int
    def __getitem__(self, i: int) -> int: return self.x if i == 0 else self.y
    def __setitem__(self, i: int, v: int):
        if i == 0: self.x = v
        else: self.y = v
    def grow(self, n: int) -> int:
        self.x += n
        return self.x
struct M:
    a: S
    b: S
    def __getitem__(self, i: int) -> S:
        log.append(f"row{i}")
        return self.a if i == 0 else self.b
class C:
    def __init__(self):
        self.hidden = S(1, 2)
        self.m = M(S(3, 4), S(5, 6))
        self.xs = [S(7, 8), S(9, 10)]
        self.pair = (S(11, 12), 13)
        self.rows = [(S(14, 15), 1)]
    @property
    def p(self) -> S:
        log.append("get")
        return self.hidden
    @p.setter
    def p(self, v: S):
        log.append("set")
        self.hidden = v
    def big(self) -> M: return self.m
    def find(self, k: int) -> S:
        for i in range(2):
            if i == k: return self.xs[i]
        return self.find(k - 1) if k > 0 else self.hidden
    def both(self) -> tuple[S, int]: return self.pair
    def __getitem__(self, i: int) -> S: return TABLE[i]
    def __setitem__(self, i: int, v: S): raise ValueError("nobody stores")
    def text(self) -> str: return f"{self.hidden} {self.m} {self.xs} {self.pair} {self.rows}"
TABLE = [S(20, 21), S(22, 23)]
def show(c: C):
    print(c.text(), TABLE, " ".join(log))
    log.clear()
def main():
    c = C()
    c.p.x = 50
    show(c)
    c.p.y += at("v", 3)
    show(c)
    c.m[at("i", 1)][at("j", 0)] = at("v", 60)
    show(c)
    c.m[at("i", 0)][at("j", 1)] *= at("v", 2)
    show(c)
    c.big()[1].y, c.big()[0].x = at("v", 1), at("w", 2)
    show(c)
    print(c.find(1).grow(at("n", 100)), c.find(3).grow(1))
    show(c)
    c.both()[0].x = 70
    c.pair[0].y -= 1
    c.rows[0][0].grow(5)
    c.pair[0][0] += 1
    show(c)
    c[1].x = 80
    c[at("i", 0)].y += c[1].x
    show(c)
    for c.p.x in range(3): pass
    show(c)
main()
C().p.x = 5
print(TABLE)
class Maybe:
    def __init__(self, there: bool):
        self.s = None
        if there: self.s = S(1, 2)
def items(there: bool):
    m = Maybe(there)
    i = at("i", 0)
    m.s[i] = at("v", 5)
    m.s[1] += 3
    m.s[0], k = 7, 8
    print(m.s, k)
items(True)
try: items(False)
except TypeError as e: print(e)
print(log)
