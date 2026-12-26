# Tuples: an index that is a constant of the module or known only while the program runs, count and index
A = 0
B = -1
WHICH: int = 1
t = (5, "x", 2.5)
print(t[A], t[B], t[WHICH].upper())

DIRS = ((0, 1), (1, 0), (0, -1), (-1, 0))
x, y = 3, 4
for k in range(4):
    dx, dy = DIRS[k]
    x += dx * (k + 1)
    y += dy * (k + 1)
    print(x, y, DIRS[-k - 1])

def pick(names, i):
    try: return names[i]
    except IndexError as e: return "IndexError " + str(e)
for i in [0, 2, -3, 3, -4]: print(pick(("a", "b", "c"), i))

u = (3, 1, 3, 2)
print(u.count(3), u.count(9), u.index(2), u.index(3))
m = ("a", 1, 2.0, True, "a")
print(m.count("a"), m.index("a"), m.count(1), m.index(2))
try: print(u.index(8))
except ValueError as e: print("ValueError", e)

calls = []
def f(n):
    calls.append(n)
    return n
print((f(1), f(2), f(3))[f(1)], calls)

class C:
    LIMIT = 10
    NAMES = ("a", "b")
    def f(self) -> int: return self.LIMIT + C.LIMIT
    def name(self, i): return self.NAMES[i]
print(C().f(), C.LIMIT, C.NAMES, [C().name(i) for i in range(2)])

counter = 0
def step():
    global counter
    counter += 1
step()
print((7, 8, 9)[counter])
