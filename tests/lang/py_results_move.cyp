# A call that makes much garbage and returns one text, or one list of numbers: the garbage goes at once, the result has to stay whole wherever it lies
import random

class Box:
    def __init__(self):
        self.text = ""
        self.numbers: list[int] = []
        self.floats: list[float] = []
        self.flags: list[bool] = []
        self.kept: list[int] = [1, 2, 3]

def words(n: int, size: int) -> str:
    parts = [f"{i}:" + "ab" * (i % size) for i in range(n)]
    return ",".join(parts)

def squares(n: int) -> list[int]:
    table = {str(i): i * i for i in range(n)}
    return [table[str(i)] for i in range(n)]

def halves(n: int) -> list[float]:
    rows = [[float(i), i / 2] for i in range(n)]
    return [row[1] for row in rows]

def odd(n: int) -> list[bool]:
    texts = [str(i) for i in range(n)]
    return [int(t[-1]) % 2 == 1 for t in texts]

def same(box: Box, n: int) -> list[int]:          # not a new list
    texts = [str(i) * 3 for i in range(n)]
    if len(texts) > 5: box.kept.append(len(texts))
    return box.kept

def either(box: Box, n: int) -> list[int]:        # sometimes a new one
    texts = [str(i) * 3 for i in range(n)]
    return box.kept if n % 2 == 0 else [len(t) for t in texts]

def piece(text: str, n: int) -> str:              # a part of a text that is made here, or of an older one
    longer = "".join([text, "-" * n, text])
    return longer[3:3 + n] if n % 3 else text[1:n]

def grown(n: int) -> str:
    s = ""
    for i in range(n): s += chr(97 + i % 26)
    return s

def fails(n: int) -> str:
    parts = [str(i) for i in range(n)]
    if n % 4 == 3: raise ValueError("no " + parts[-1] + " today, which is a rather long text")
    return " ".join(parts)

def work(box: Box, n: int):
    box.text = words(n, 1 + n % 30)
    box.numbers = squares(n)
    box.floats = halves(n)
    box.flags = odd(n)

box = Box()
total = 0
for n in list(range(0, 40)) + [100, 1000, 3000, 9000, 20000, 7]:
    work(box, n)
    garbage = [str(i) * 4 for i in range(200)]     # takes the place of what has gone
    assert box.text == words(n, 1 + n % 30) and box.numbers == [i * i for i in range(n)], n
    assert box.floats == [i / 2 for i in range(n)] and box.flags == [i % 2 == 1 for i in range(n)], n
    box.numbers.append(n)
    box.floats.append(0.5)
    box.text += "!"
    assert len(box.numbers) == n + 1 and box.floats[-1] == 0.5 and box.text[-1] == "!"
    total += len(garbage) + len(box.text) + sum(box.numbers)
print(total)

for n in range(30):
    a = same(box, n)
    assert a is box.kept
    a.append(n)
    b = either(box, n)
    if n % 2 == 0: assert b is box.kept
    else: assert b == [len(str(i)) * 3 for i in range(n)]
print(len(box.kept), box.kept[-3:], sum(box.kept))

long = "0123456789" * 9
for n in (1, 2, 3, 4, 5, 20, 33, 60, 90, 40000, 70000):
    p = piece(long, n)
    junk = [long + str(i) for i in range(50)]
    print(n, len(p), p[:12], p[-3:], hash(p) == hash(p[:1] + p[1:]), len(junk))
for n in (0, 1, 15, 16, 17, 31, 32, 100, 5000, 33000, 100000):
    g = grown(n)
    h = {g: n}
    assert h[grown(n)] == n and g == grown(n), n
print(sum(len(grown(n)) for n in range(200)))

errors: list[str] = []
box2 = Box()
for n in range(40):
    try: box2.text = fails(n)
    except ValueError as e: errors.append(str(e))
    assert box2.text == " ".join(str(i) for i in range(n if n % 4 != 3 else n - 1))
print(len(errors), errors[-1])

# many rounds, results that are kept, results inside of results
kept: list[str] = []
rows: list[list[int]] = []
for i in range(3000):
    kept.append(words(3 + i % 20, 4))
    rows.append(squares(2 + i % 9))
for i in range(3000):
    assert kept[i] == words(3 + i % 20, 4) and rows[i] == [k * k for k in range(2 + i % 9)], i
print(words(len(squares(12)), len(words(3, 3))), len("".join(kept)), sum(map(len, rows)))

# results that fill their memory to the last byte, of every length around the classes of sizes
def filled(n: int) -> list[int]:
    out: list[int] = []
    waste = [[k] for k in range(50)]
    for i in range(n): out.append(i * 3 + len(waste))
    return out

class Holder:
    def __init__(self): self.x: list[int] = []
    def fill(self, n: int): self.x = filled(n)

h = Holder()
wrong = 0
for n in list(range(1, 1300)) + list(range(2030, 2070)) + list(range(4080, 4110)):
    h.fill(n)
    if len(h.x) != n or h.x[0] != 50 or h.x[-1] != n * 3 + 47 or sum(h.x) != 3 * (n - 1) * n // 2 + 50 * n: wrong += 1
print("lengths", wrong)

# a large result in the memory that another large list of the same call has given back
def helper(n: int) -> int:
    a = [0] * n
    for i in range(n): a[i] = i * 3 % 7
    t = 0
    for i in range(0, n, 5): t += a[a[i]]
    return t

def after_helper(n: int) -> list[int]:
    t = helper(n)
    parts = [str(t + i) for i in range(20)]
    return [len(parts) + t % 3] * n

def kept_results():
    wrong = 0
    keep: list[list[int]] = []
    for k in range(40):
        x = after_helper(100000 + k)
        x[0] = k
        for i in range(1, len(x)): x[i] = k
        keep.append(x)
        if len(keep) > 5: keep.pop(0)
        for z in keep:
            if sum(z) != z[0] * len(z): wrong += 1
    print("kept", wrong)
kept_results()
