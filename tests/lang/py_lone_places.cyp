# Large texts, and lists of numbers, in fields and variables that get new ones again and again: the memory of an old one goes back at once when nobody else
# has it. Here somebody else often has it, in every way there is. After each change other large objects take the free memory, so whoever still
# reads there sees their contents. (Objects that are copied: py_lone_twins.cyp)
N = 60000
def text(k: int) -> str: return chr(97 + k % 26) * (N + k)
def numbers(k: int) -> list[int]: return [k] * (N // 4 + k)
def total(s: str) -> str: return f"{len(s)} {s[0]} {s.count(s[0])}"
def tally(xs: list[int]) -> str: return f"{len(xs)} {xs[0]} {sum(xs)}"
filler: list[str] = []
def fill():
    filler.clear()
    for i in range(6): filler.append("#" * (N + 7 * i))
    rows = [[-9] * (N // 4 + i) for i in range(6)]
    if len(rows) != 6: print("never")

class Page:
    source: str = ""
    shown: str = ""
    row: list[int] = []
    other: list[int] = []

    def __init__(self, k: int):
        self.source = text(k)
        self.shown = text(k + 1)
        self.row = numbers(k)
        self.other = numbers(k + 1)
    def renew(self, k: int) -> int:
        self.shown = text(k)
        self.row = numbers(k)
        fill()
        return k

# --- lone: nobody else has them
class Lone:
    shown: str = ""
    row: list[int] = []
    built: list[int] = []
    result: int = 0
    def step(self, k: int):
        self.shown = text(k)
        self.row = numbers(k)
        built: list[int] = []
        for i in range(N // 4): built.append(i % 7 + k)
        self.built = built
        self.result += len(self.shown) + self.row[5] + len(self.built) + (1 if self.shown.startswith("a") else 0)
def lone():
    x = Lone()
    for k in range(40):
        x.step(k)
        fill()
        if k % 13 == 0: print(total_seen(x.shown), tally_seen(x.row), tally_seen(x.built), x.result)
def total_seen(s: str) -> str: return f"{len(s)} {s[0]} {s.count(s[0])}"
def tally_seen(xs: list[int]) -> str:
    t = 0
    for x in xs: t += x
    return f"{len(xs)} {xs[0]} {t}"

# --- the new value is one that somebody has already
def same(s: str) -> str: return s
def same_list(xs: list[int]) -> list[int]: return xs
def marked(s: str, k: int) -> str: return s.replace("z", "y") if k % 2 else s + "!"
class Older:
    base: str = ""
    row: list[int] = []
    shown: str = ""
    seen: list[int] = []
    def step(self, k: int):
        self.shown = marked(self.base, k)
        self.seen = same_list(self.row) if k % 2 else numbers(k)
def older():
    x = Older()
    x.base, x.row = text(3), numbers(3)
    for k in range(6):
        x.step(k)
        fill()
        print(total_seen(x.base), tally_seen(x.row), len(x.shown), x.shown[-1], tally_seen(x.seen))

# --- a function that also remembers what it returns
memory: dict[int, str] = {}
rows: list[list[int]] = []
def remembered(k: int) -> str:
    s = text(k)
    memory[k] = s
    return s
def remembered_row(k: int) -> list[int]:
    xs = numbers(k)
    rows.append(xs)
    return xs
class Cached:
    shown: str = ""
    row: list[int] = []
def cached():
    x = Cached()
    for k in range(5):
        x.shown = remembered(k)
        x.row = remembered_row(k)
        fill()
    print([total(memory[k]) for k in range(5)])
    print([tally(r) for r in rows])

# --- somebody else gets it from the field
def aliases():
    p = Page(1)
    a, b = p.shown, p.row
    in_list, in_dict, in_tuple = [p.shown], {"x": p.row}, (p.shown, p.row)
    later = lambda: total(a) + tally(b)
    part = p.shown[10:N - 10]
    p.renew(5)
    print(total(a), tally(b), total(in_list[0]), tally(in_dict["x"]), total(in_tuple[0]), tally(in_tuple[1]), later(), total(part))

class Slices:
    shown: str = ""
    def head(self) -> str: return self.shown[:N // 2]
    def step(self, k: int): self.shown = text(k)
def slices():
    x = Slices()
    x.step(1)
    parts = []
    for k in range(2, 6):
        parts.append(x.head())
        x.step(k)
        fill()
    print([total(s) for s in parts])

class Stripped:
    shown: str = ""
    def step(self, k: int): self.shown = "  " + text(k)
def stripped():
    x = Stripped()
    keep = []
    for k in range(4):
        x.step(k)
        keep.append(x.shown.strip())
        x.step(k + 10)
        fill()
    print([total(s) for s in keep])

# --- it is replaced while somebody looks at it
class Busy:
    shown: str = ""
    row: list[int] = []
    def renew(self, k: int) -> int:
        self.shown = text(k)
        self.row = numbers(k)
        fill()
        return k
def in_loops():
    x = Busy()
    x.renew(1)
    n = 0
    for c in x.shown:
        n += ord(c)
        if n == 98 * 100: x.renew(2)
    t = 0
    for v in x.row:
        t += v
        if t == 200: x.renew(3)
    print(n, t)
class Busy2:
    shown: str = ""
    row: list[int] = []
    def renew(self, k: int) -> int:
        self.shown = text(k)
        self.row = numbers(k)
        fill()
        return k
def watch(s: str, xs: list[int], x: Busy2) -> str:
    x.renew(7)
    return f"{len(s)} {s[-1]} {s.count(s[0])} {len(xs)} {xs[-1]} {sum(xs)}"
def in_calls():
    x = Busy2()
    x.renew(1)
    print(watch(x.shown, x.row, x))
class Busy3:
    shown: str = ""
    row: list[int] = []
    def renew(self, k: int) -> int:
        self.shown = text(k)
        self.row = numbers(k)
        fill()
        return k
def in_expressions():
    x = Busy3()
    x.renew(1)
    print(x.shown == text(x.renew(1)), x.row == numbers(x.renew(1)), x.shown.count(chr(96 + x.renew(2))), x.row.count(x.renew(4) - 2))

# --- an exception takes it along
class Failure(Exception):
    def __init__(self, s: str):
        super().__init__(s)
        self.s = s
failures: list[Failure] = []
def failing(k: int) -> str:
    s = text(k)
    try:
        raise Failure(s)
    except Failure as e:
        failures.append(e)
    return s
class Failed:
    shown: str = ""
def exceptions():
    x = Failed()
    for k in range(4):
        x.shown = failing(k)
        fill()
    print([total(e.s) for e in failures], total_seen(x.shown))

# --- variables
def next_row(xs: list[int], k: int) -> list[int]: return [x + k for x in xs]
def variables():
    row = numbers(1)
    for k in range(5):
        row = next_row(row, k)
        fill()
    print(tally_seen(row))
    row2 = numbers(2)
    old = row2
    history = []
    for k in range(5):
        old = row2
        row2 = next_row(row2, k)
        history.append(row2)
        fill()
        print(tally(old), tally(row2))
    print([tally(h) for h in history])
def walked():
    row = numbers(1)
    t, n = 0, 0
    for x in row:
        t += x
        n += 1
        if n % 5000 == 0:
            row = next_row(row, 1)
            fill()
    print(t, n, tally_seen(row))
def texts():
    s = text(1)
    parts = []
    for k in range(4):
        parts.append(s[5:])
        s = marked(s, k)
        s = s + str(k)
        fill()
    print(total(s), [total(p) for p in parts])
def by_two():
    a, b = numbers(1), numbers(2)
    for k in range(5):
        a, b = b, next_row(a, k)
        fill()
    print(tally_seen(a), tally_seen(b))

# --- a list that is given to a field and used on
class Given:
    row: list[int] = []
def given():
    x = Given()
    keep = []
    for k in range(4):
        xs: list[int] = []
        for i in range(N // 4): xs.append(k)
        x.row = xs
        if k % 2: xs.append(k)
        keep.append(xs)
        x.row = numbers(k)
        fill()
    print([tally(r) for r in keep], tally_seen(x.row))
class Given2:
    row: list[int] = []
    def step(self, k: int) -> int:
        xs: list[int] = []
        for i in range(N // 4): xs.append(k)
        get = lambda: xs[-1] + len(xs)
        self.row = xs
        self.row = numbers(k)
        fill()
        return get()
def captured(): print([Given2().step(k) for k in range(4)])
class Given3:
    row: list[int] = []
    def step(self, k: int) -> int:
        xs: list[int] = []
        for i in range(N // 4): xs.append(k + 1)
        self.row = xs
        self.row = numbers(k)
        fill()
        return xs[N // 5] + len(xs)
def looked_at(): print([Given3().step(k) for k in range(4)])

# --- a method of a derived class, and a field that one of the classes gives away
class Shape:
    data: list[int] = []
    def make(self, k: int): self.data = numbers(k)
    def give(self) -> list[int]: return []
class Round(Shape):
    def make(self, k: int): self.data = numbers(k + 100)
class Sharp(Shape):
    def give(self) -> list[int]: return self.data
def shapes():
    all: list[Shape] = [Shape(), Round(), Sharp()]
    keep = []
    for k in range(4):
        for s in all:
            s.make(k)
            keep.append(s.give())
        fill()
    print([tally(r) for r in keep if r])

# --- what a function value gives back
def twice(f, k: int) -> str: return f(k) + f(k)
class Called:
    shown: str = ""
    def step(self, f, k: int): self.shown = f(k)
def called():
    x = Called()
    kept = []
    def make(k: int) -> str:
        s = text(k)
        kept.append(s)
        return s
    for k in range(4):
        x.step(make, k)
        fill()
    for k in range(4):
        x.step(lambda k: twice(text, k), k)
        fill()
    print([total(s) for s in kept], total_seen(x.shown))

lone(); older(); cached(); aliases(); slices(); stripped(); in_loops(); in_calls(); in_expressions(); exceptions(); variables(); walked(); texts(); by_two(); given(); captured(); looked_at(); shapes(); called()

# texts that share the memory of the text in a field, made by functions that got it as a parameter
def part_by_bytes(s: str, a: int, b: int) -> str: return s.encode()[a:b].decode()
def there_and_back(s: str) -> str:
    b = s.encode()
    return b.decode()
def straight(s: str) -> str: return s.encode().decode()
class PageOfText:
    shown: str = ""
    def step(self, k: int): self.shown = chr(97 + k % 26) * (60000 + k)
def fill_up() -> int: return sum(len("#" * (60000 + 7 * i)) for i in range(6))
def sharing():
    p = PageOfText()
    p.step(1)
    keep = []
    for k in range(4):
        keep.append(part_by_bytes(p.shown, 5, 59995))
        keep.append(there_and_back(p.shown))
        keep.append(straight(p.shown))
        p.step(k + 2)
        fill_up()
        p.step(k + 2)
    print([(len(s), s[0], s[-1], s.count(s[0])) for s in keep])
sharing()

# the list of a variable goes to a field that others read from: the memory is not the variable's own any more
def many_of(k: int) -> list[int]: return [k] * (20000 + k)
class RowBox:
    def __init__(self):
        self.row: list[int] = []
    def make(self):
        xs = many_of(1)
        for k in range(4): xs = many_of(k)
        self.row = xs
    def pass_on(self) -> list[int]: return self.row
    def by_loop(self, rows: list[list[int]]) -> int:
        n = 0
        for q in rows: n += q[3]
        q = many_of(5)
        n += q[9]
        q = many_of(6)
        return n + q[1]
    def by_round(self) -> int:
        q = many_of(0)
        n = 0
        for k in range(5):
            parts = [str(k + i) + "x" for i in range(6)]
            n += len(parts[k]) + len(parts)
            if k == 3: q = self.row
        n += q[7]
        q = many_of(5)
        return n + q[9]
def row_boxes():
    c = RowBox()
    c.make()
    print(c.by_loop([c.pass_on()]), len(c.row), sum(c.row))
    c.make()
    print(len(c.pass_on()), c.by_round(), len(c.row), sum(c.row))
row_boxes()

# a field gets what a loop, a tuple or a pattern gave to a variable
def taken_numbers(k: int) -> list[int]: return [k] * (20000 + k)
class TakenA:
    row: list[int] = []
    def last(self, rows: list[list[int]]):
        xs: list[int] = []
        for xs in rows: pass
        self.row = xs
    def fresh(self, k: int): self.row = taken_numbers(k)
class TakenB:
    row: list[int] = []
    def last(self, rows: list[tuple[int, list[int]]]):
        xs: list[int] = [0]
        for k, xs in rows:
            if k == 2: break
        self.row = xs
    def fresh(self, k: int): self.row = taken_numbers(k)
class TakenC:
    row: list[int] = []
    def last(self, rows: dict[int, list[int]]):
        xs: list[int] = [0]
        for k, xs in rows.items():
            if k == 2: break
        self.row = xs
    def fresh(self, k: int): self.row = taken_numbers(k)
class TakenD:
    row: list[int] = []
    def last(self, t: tuple[int, list[int]]):
        xs: list[int] = [0]
        k, xs = t
        self.row = xs
    def fresh(self, k: int): self.row = taken_numbers(k)
class TakenE:
    row: list[int] = []
    def last(self, t: tuple[int, list[int]]):
        xs: list[int] = [0]
        match t:
            case (3, xs): pass
            case _: pass
        self.row = xs
    def fresh(self, k: int): self.row = taken_numbers(k)
def taken():
    rows = [taken_numbers(k) for k in range(1, 4)]
    b = TakenA()
    b.last(rows)
    b.fresh(7)
    b.fresh(8)
    print([len(r) for r in rows], b.row[0])
    pairs = [(k, taken_numbers(k)) for k in range(1, 4)]
    c = TakenB()
    c.last(pairs)
    c.fresh(7)
    c.fresh(8)
    print([len(r[1]) for r in pairs], c.row[0])
    d = {k: taken_numbers(k) for k in range(4)}
    e = TakenC()
    e.last(d); e.fresh(7); e.fresh(8)
    print([len(d[r]) for r in d], e.row[0])
    t = (3, taken_numbers(4))
    f = TakenD()
    f.last(t); f.fresh(7); f.fresh(8)
    print(len(t[1]), f.row[0])
    g = TakenE()
    g.last(t); g.fresh(7); g.fresh(8)
    print(len(t[1]), g.row[0])
taken()
