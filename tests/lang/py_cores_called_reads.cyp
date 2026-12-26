# A loop sets a variable of the module, and functions that its rounds call read it: they have to find the value of their round, with --cores, too.
# Every reader works a while before it looks, so that another round would have set the variable meanwhile.
def wait(n: int) -> int:
    t = n
    for k in range(20000): t = (t * 31 + k) % 1000003
    return t
def busy(n: int) -> int: return wait(n) % 7
N = 100
def check(name: str, got: list[str], want: list[str]):
    wrong = [i for i in range(len(want)) if got[i] != want[i]]
    print(name, "right" if len(got) == len(want) and not wrong else f"{len(wrong)} of {len(want)} rounds are wrong, the first is {wrong[:1]}")

# a function, straight behind the store
a = 0
def read_a() -> str:
    w = busy(a)
    return f"{a} {w - w}"
out: list[str] = []
for i in range(N):
    a = i * 3
    out.append(read_a())
check("function", out, [f"{i * 3} 0" for i in range(N)])

# a lambda that another function calls, with an error that somebody catches
b = 0.0
def attempt(f) -> str:
    try: return f"{busy(1) * 0} {f()}"
    except (ValueError, OverflowError) as e: return type(e).__name__
texts = ["nan", "inf", "2.5", "-7.25"] * (N // 4)
out = []
for s in texts:
    b = float(s)
    out.append(attempt(lambda: str(int(b))))
check("lambda", out, ["ValueError", "OverflowError", "0 2", "0 -7"] * (N // 4))

# a function that a function calls, and a method
c = "none"
def inner() -> str: return c + str(busy(2) * 0)
def outer() -> str: return "<" + inner() + ">"
class Reader:
    def __init__(self, n: int): self.n = n
    def look(self) -> str: return f"{busy(self.n) * 0} {c} {self.n}"
    def __str__(self) -> str: return "shows " + c + str(busy(self.n) * 0)
out = []
for i in range(N):
    c = f"text {i}"
    out.append(outer() + Reader(i).look() + f"{Reader(i)}")
check("method", out, [f"<text {i}0>0 text {i} {i}shows text {i}0" for i in range(N)])

# before the store: the value of the round before
d = -1
def read_d() -> str: return str(d + busy(3) * 0)
out = []
for i in range(N):
    before = read_d()
    d = i
    out.append(before + " " + read_d())
check("before", out, [f"{i - 1} {i}" for i in range(N)])

# only some rounds set it
e = -1
def read_e() -> str: return str(e + busy(4) * 0)
out = []
for i in range(N):
    if wait(i) % 3 == 0: e = i
    out.append(read_e())
want: list[str] = []
last = -1
for i in range(N):
    if wait(i) % 3 == 0: last = i
    want.append(str(last))
check("sometimes", out, want)

# a sum that is read on the way
total = 0
def so_far() -> str: return str(total + busy(5) * 0)
out = []
for i in range(N):
    total += i
    out.append(so_far())
check("sum", out, [str(i * (i + 1) // 2) for i in range(N)])

# functions as values, and a generator that was made before the loop
f = 0
def read_f() -> str: return str(f + busy(6) * 0)
def twice_f() -> str: return str(2 * f + busy(6) * 0)
readers = [read_f, twice_f]
def watch():
    while True: yield str(f + busy(7) * 0)
watcher = watch()
out = []
for i in range(N):
    f = i + busy(i) * 0
    out.append(readers[i % 2]() + " " + next(watcher))
check("values", out, [f"{i if i % 2 == 0 else 2 * i} {i}" for i in range(N)])

# in a function, with global; and a variable that is deleted on the way
g = 0
def read_g() -> str: return str(g + busy(8) * 0)
def run() -> list[str]:
    global g
    out: list[str] = []
    for i in range(N):
        g = i * i
        out.append(read_g())
    return out
check("global", run(), [str(i * i) for i in range(N)])
def gone() -> str:
    v = 5
    out = ""
    for i in range(N):
        w = wait(i)
        try: out += str(v + w * 0)
        except NameError: return f"{len(out)}, then no value"
        if i == N // 2: del v
    return out
check("del", [gone()], [f"{N // 2 + 1}, then no value"])
