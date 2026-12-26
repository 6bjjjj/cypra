class P:
    def __init__(self, x, y=0):
        self.x = x
        self.y = y
        self.log = []
        self.best = 0
    def move(self, dx):
        self.x += dx
        self.log.append(self.x)
        self.best = max(self.best, self.x)

p = P(1)
q = P(2.5, 3)
p.move(1.5)
q.move(0.5)
print(f"{p.x:.1f} {q.x:.1f} {q.y:.1f} {p.best:.1f} {len(p.log)}")

total = 0
def add(v):
    global total
    total += v
add(1.5)
add(2)
print(total)

def mean(xs: list[float]) -> float:
    return sum(xs) / len(xs)
data = [1, 2, 4]
print(f"{mean(data):.3f}")

class Grid:
    def __init__(self, w, h):
        self.cells = [[0] * w for _ in range(h)]
        self.names = {}
    def set(self, x, y, v):
        self.cells[y][x] = v
g = Grid(2, 2)
g.set(0, 1, 2.5)
print(sum(sum(r) for r in g.cells))
g.names["a"] = 1
g.names["b"] = 2

class Account:
    interest = 0
    def __init__(self, owner, balance=0):
        self.owner = owner
        self.balance = balance
    def deposit(self, amount):
        self.balance += amount
        return self.balance
a = Account("Ali")
a.deposit(100)
a.deposit(50.25)
b = Account("Sara", 10.5)
print(a.balance, b.balance)
def half(xs):
    ys = [0] * len(xs)
    for i, x in enumerate(xs):
        ys[i] = x / 2
    return ys
print(half([1, 2, 3]))
stats = {"min": 0, "max": 0}
def update(x):
    stats["min"] = min(stats["min"], x)
    stats["max"] = max(stats["max"], x)
for v in [1.5, -2.5]:
    update(v)
print(stats)
