# What a round of a loop allocates is given back at its end when nothing can reach it. Every loop here makes garbage, and one new object finds
# a way out of it: the values have to be intact after the memory was used again.
from collections import Counter, OrderedDict, defaultdict, deque
import heapq

class Node:
    def __init__(self, v: int, name: str):
        self.v = v
        self.name = name
        self.kids: list["Node"] = []
        self.next: "Node | None" = None
        self.note = ""

    def total(self) -> int: return self.v + len(self.name) + sum(k.total() for k in self.kids)
    def rename(self, s: str): self.note = s + "!"
    def link(self, other: "Node"): self.next = other

class Box:
    def __init__(self):
        self.items: list[Node] = []
        self.last: "Node | None" = None
        self.words: dict[str, int] = {}
        self.text = "-"

    def put(self, n: Node):
        self.last = n
        self.items.append(n)
    def deep(self, s: str): self.items[0].kids[0].note = s

def garbage(n: int) -> int: # work that leaves nothing behind
    a = [Node(i, "g" + str(i)) for i in range(n)]
    a[0].kids = [Node(j, "kid") for j in range(3)]
    return sum(x.total() for x in a) + len(",".join(str(x.v) for x in a))

def churn():
    t = 0
    for i in range(200): t += garbage(1 + i % 9)
    return t

def show(what: str, x): print(what, churn(), x)

def appended():
    out = []
    names = []
    small = []
    for i in range(50):
        g = garbage(5)
        out.append(Node(i, f"n{i}"))
        names.append("name" + str(g + i))
        small.append(i * g)
    show("appended", (sum(n.total() for n in out), names[7], names[-1], small[3], small[49]))

def assigned():
    last = ""
    best = Node(-1, "none")
    keep = [0]
    sometimes = "never"
    for i in range(60):
        g = garbage(4)
        last = "last" + str(i + g)
        n = Node(i * 7 % 31, "b" + str(i))
        if n.v > best.v: best = n
        if i % 25 == 3: sometimes = f"round {i}"
        if i == 30: keep = [i, g, len(last)]
    show("assigned", (last, best.name, best.v, sometimes, keep))

def fields():
    b = Box()
    b.put(Node(1, "first"))
    b.items[0].kids.append(Node(2, "child"))
    alias = b.items[0]
    for i in range(40):
        garbage(6)
        b.text = "t" + str(i)
        alias.rename("alias" + str(i))
        if i == 20: b.deep("deep" + str(i))
        if i == 21: alias.link(Node(i, "linked" + str(i)))
    show("fields", (b.text, alias.note, b.items[0].kids[0].note, alias.next.name if alias.next else "?"))

def connect(a: Node, b: Node): a.kids.append(b)
def first(b: Box) -> Node: return b.items[0]
def pick(a: Node, b: Node, left: bool) -> Node: return a if left else b
def through_calls():
    b = Box()
    b.put(Node(1, "root"))
    old = Node(5, "old")
    for i in range(40):
        garbage(3)
        connect(first(b), Node(i, "c" + str(i)))
        pick(old, Node(0, "new"), i % 2 == 0).note = "picked" + str(i)
    show("calls", (b.items[0].total(), old.note))

registry: list[Node] = []
counter = 0
title = ""
class Registered(Node):
    def __init__(self, v: int):
        super().__init__(v, "reg" + str(v))
        registry.append(self)
def set_title(s: str):
    global title, counter
    title = "<" + s + ">"
    counter += 1
def globals_():
    for i in range(30):
        garbage(4)
        r = Registered(i)
        set_title(str(i * 3))
    show("globals", (len(registry), registry[4].name, registry[29].name, title, counter))

def closures():
    last = "none"
    seen = []
    def remember(s: str):
        nonlocal last
        last = s * 2
        seen.append(s)
    makers = []
    for i in range(30):
        garbage(4)
        text = "x" + str(i)
        remember(text)
        makers.append(lambda k: text + str(k))
    adders = [lambda k, i=i: "d" * i + str(k) for i in range(5)]
    show("closures", (last, seen[3], seen[-1], makers[2](1), makers[-1](2), adders[3](9)))

def dictionaries():
    d: dict[int, int] = {}
    names: dict[str, int] = {}
    groups = defaultdict(list)
    c = Counter()
    s = set()
    o = OrderedDict()
    for i in range(300):
        g = garbage(2)
        d[i * 17 % 101] = i
        names["k" + str(i % 40)] = g + i
        groups[i % 7].append("v" + str(i))
        c["w" + str(i % 13)] += 1
        s.add("s" + str(i % 50))
        o[str(i % 30)] = [i]
        if i % 3 == 0: o.move_to_end(str(i % 30))
    show("dictionaries", (len(d), d[100], names["k7"], len(names), groups[3][5], c["w4"], sorted(s)[:4], list(o)[:3], o["9"]))

def numbers(n: int):
    text = ""
    for i in range(n):
        text = "g" + str(i)
        yield [i, len(text)]
def generators():
    it = numbers(50)
    total = 0
    last = [0]
    for i in range(20):
        garbage(3)
        x = next(it)
        total += x[0] * x[1]
        if i % 5 == 0: last = x
    rest = list(it)
    show("generators", (total, last, len(rest), rest[0], rest[-1]))
def yielded():
    for i in range(10):
        a = [Node(k, "y" + str(k)) for k in range(4)]
        yield a[i % 4].name + str(i)

class Problem(Exception):
    def __init__(self, text: str, data: list[int]):
        super().__init__(text)
        self.data = data
def risky(i: int) -> int:
    a = [Node(k, "r" + str(k)) for k in range(5)]
    if i % 4 == 1: raise Problem("problem " + str(i), [i, i * 2, len(a)])
    return len(a)
def exceptions():
    kept = []
    total = 0
    text = ""
    for i in range(40):
        try: total += risky(i)
        except Problem as e:
            kept.append(e.data)
            text = str(e)
        finally: total += garbage(2)
    try:
        for i in range(10):
            garbage(3)
            if i == 6: raise Problem("out " + str(i), [i] * 3)
    except Problem as e: kept.append(e.data); text += str(e)
    show("exceptions", (total, kept[2], kept[-1], text))

def found(n: int) -> Node:
    for i in range(100):
        a = [Node(k, "f" + str(i)) for k in range(5)]
        if i == n: return a[2]
    return Node(0, "")
def leaving():
    x = Node(0, "")
    for i in range(50):
        y = Node(i, "left" + str(i))
        garbage(3)
        if i == 17:
            x = y
            break
    else: x = Node(1, "no")
    show("leaving", (found(33).name, found(8).v, x.name))

def carried():
    prev = ""
    rounds = []
    changes = 0
    cur = "start"
    for i in range(80):
        a = [str(k) for k in range(i % 6)]
        if i % 9 == 0: cur = "cur" + str(i) + "".join(a) # most rounds see the value of an earlier one
        if cur != prev: changes += 1
        prev = cur
        if i % 20 == 5: rounds.append(cur + prev)
    fib, nxt = [0], [1]
    for i in range(20): fib, nxt = nxt, [a + b for a, b in zip(fib + [0] * (len(nxt) - len(fib)), nxt)] + [i]
    show("carried", (changes, rounds, nxt[:4], len(nxt)))

def rows():
    table = [[0] * 5 for _ in range(6)]
    words = ["a"] * 5
    cells = [["x"] * 3 for _ in range(4)]
    data = list(range(10))
    for i in range(60):
        g = garbage(2)
        table[i % 6] = [i + k for k in range(5)]
        words[i % 5] = "w" + str(i)
        cells[i % 4][i % 3] = "c" + str(g + i)
        data[2:4] = [i, i + 1, i + 2][: 2]
        if i == 40: words.sort(key=lambda s: len(s) * 100 - ord(s[-1]))
    show("rows", (table, words, cells, data))

def chain():
    head = None
    stack = [Node(0, "s")]
    total = 0
    for i in range(30):
        garbage(2)
        n = Node(i, "h" + str(i))
        n.next = head
        head = n
    while stack:
        n = stack.pop()
        total += n.total()
        if n.v < 5:
            stack.append(Node(n.v + 1, n.name + "a"))
            stack.append(Node(n.v + 2, n.name + "b"))
    k, names = head, []
    while k is not None:
        names.append(k.name)
        k = k.next
    show("chain", (names[:3], names[-1], total))

def containers():
    q = deque()
    h: list[tuple[int, str]] = []
    pairs = []
    for i in range(50):
        garbage(2)
        q.append("q" + str(i))
        if len(q) > 6: q.popleft()
        heapq.heappush(h, (i * 37 % 41, "h" + str(i)))
        pairs.append((i, ["p" + str(i)]))
    show("containers", (list(q), heapq.heappop(h), heapq.heappop(h), pairs[7], pairs[-1]))

class Loud:
    def __init__(self, v: int):
        self.v = v
        self.shown = ""
    def __str__(self) -> str:
        self.shown = "shown" + str(self.v)
        return "L" + str(self.v)
    def __eq__(self, other) -> bool:
        self.shown = "compared" + str(self.v)
        return isinstance(other, Loud) and self.v == other.v
    def __hash__(self) -> int: return self.v
def hidden_methods():
    a, b, c = Loud(1), Loud(2), Loud(1)
    n = 0
    for i in range(30):
        n += len(str(a)) + garbage(2)
        n += len(f"{b}")
        if c == a: n += 1
    show("hidden", (n, a.shown, b.shown, c.shown))

def walrus():
    last = [0]
    n = 0
    for i in range(40):
        garbage(2)
        if len(last := [i] * (i % 4 + 1)) > 2: n += len(last)
        if (m := "m" + str(i)) and i == 11: kept = m
    show("walrus", (last, n, m, kept))

def nested():
    out = []
    total = 0
    for i in range(12):
        row = []
        for j in range(12):
            t = [Node(j, str(i)) for _ in range(3)]
            total += sum(x.total() for x in t)
            if j % 5 == i % 5: row.append("r" + str(i * j))
        total += len("".join(row))
        if i % 4 == 0: out.append(row)
        for j in range(5):
            word = "z" * j + str(total)
            total += garbage(1) + len(word)
    show("nested", (total, out))

def collect(n: Node, out: list[str]):
    out.append(n.name + str(n.v))
    for k in n.kids: collect(k, out)
def recursion():
    root = Node(1, "top")
    for i in range(6):
        root.kids.append(Node(i, "k"))
        root.kids[i].kids.append(Node(i * i, "kk"))
    out: list[str] = []
    count = 0
    for i in range(20):
        part: list[str] = []
        collect(root, part)
        count += len(part)
        if i == 9: collect(root, out)
    show("recursion", (count, len(out), out[-1]))

def twice(a: list[int]) -> list[int]: return a
def aliases():
    a = [1]
    b = a
    for i in range(30):
        garbage(3)
        c = twice(b)
        c.append(i * 1000)
    holder = [[0], [0]]
    x = holder[1]
    for i in range(20):
        garbage(3)
        y = [i, i + 1]
        holder[0] = y
        x.extend(y)
    show("aliases", (len(a), a[-1], holder[0], len(holder[1]), holder[1][-1]))

def some_rounds():
    out = 0
    seen = ""
    for i in range(60):
        g = garbage(3)
        if i % 7 == 0:
            name = "since" + str(i)      # the other rounds read what an earlier one has left
            group = [Node(i, name), Node(g, "x")]
        if i > 0 and i % 7 == 0: out += len(before)
        before = name + str(g)
        out += len(name) + group[0].v + group[1].total()
        if i % 20 == 6: seen += name + group[0].name
        for j in range(4):
            if j == 0: inner = ["in" + str(i)] * 2
            out += len(inner[j % 2]) + garbage(1)
    print("some rounds", churn(), out, seen)

def through_some_rounds():
    names = ["first"]
    boxes = [Box()]
    ages: dict[str, int] = {}
    for i in range(40):
        g = garbage(3)
        if i % 4 == 0:
            also = names                 # the compiler cannot know that every round has these: it checks when they are read
            box = boxes[0]
            more = ages
        also.append("name" + str(i + g))
        box.put(Node(i, "node" + str(i)))
        more["age" + str(i % 9)] = i
        box.words["w" + str(i)] = g
    show("through some rounds", (names[1], names[-1], len(names), boxes[0].items[5].name, boxes[0].words["w39"], ages["age3"]))

for f in (through_some_rounds, some_rounds, appended, assigned, fields, through_calls, globals_, closures, dictionaries, generators, exceptions, leaving, carried, rows, chain, containers, hidden_methods, walrus, nested, recursion, aliases): f()
print(list(yielded()), churn())

# the same at module level
kept: list[str] = []
word = "none"
for i in range(40):
    parts = ("a,b" + str(i)).split(",")
    garbage(3)
    if i % 10 == 0: kept.append(parts[1])
    if i == 25: word = parts[1] + parts[0]
print(kept, word, churn())
