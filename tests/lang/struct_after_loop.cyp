struct Pt:
    x: int
    y: float
    def move(self, d: int): self.x += d
def f(n: int) -> int:
    for i in range(n):
        p = Pt(i, 0.5)
    p.x += 100
    p.move(1000)
    q = p
    q.x = 5
    print(p.x, p.y, p, q.x)
    return p.x
print(f(5))
try: f(0)
except UnboundLocalError as e: print(e)
for k in range(3): g = Pt(k, 1.5)
g.x = 50
g.move(1)
print(g)
def gen(n: int):
    for i in range(n):
        r = Pt(i, 2.5)
        yield i
    r.x += 7
    yield r.x
print(list(gen(3)))
def none(n: int):
    for i in range(n): h = Pt(i, 0.0)
    h.x = 1
    print("not reached")
try: none(0)
except UnboundLocalError as e: print(e)
for k in range(0): late = Pt(k, 1.5)
try: late.x = 1
except NameError as e: print(e)
