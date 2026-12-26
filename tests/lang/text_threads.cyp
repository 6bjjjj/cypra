# Texts that travel between threads: short ones, long ones, parts of longer ones, growing ones, None, inside of everything that holds them
class Note:
    title: str
    body: str? = None
    tags: dict[str, str]
    def __init__(self, title: str):
        self.title = title
        self.tags = {}

enum Shape:
    Named(name: str, size: int)
    Empty

def grown(n: int, unit: str) -> str:
    s = ""
    for _ in range(n): s += unit
    return s

def echo(s: str) -> str: return s
def maybe(s: str?) -> str?: return None if s is None else s + "!"
def twice(s: str) -> str:
    s += "|"
    s += s
    return s

def edit(n: Note) -> Note:
    n.title += " (seen)"
    if n.body is not None: n.body += " and more"
    n.tags["who"] = "the other thread"
    n.tags["title of the note"] = n.title
    n.late = n.title[2:]
    return n

def describe(s: Shape) -> str:
    match s:
        case Named(name, size): return f"{name}:{size}"
        case Empty: return "nothing"

def feed(c: Channel[str], n: int):
    base = grown(n, "0123456789")
    for i in range(n * 10): c.send(base[:i])
    c.close()

def feed_maybe(c: Channel[str?], xs: list[str?]):
    for x in xs: c.send(x)
    c.close()

def feed_pairs(c: Channel[tuple[str, int, str]]):
    for i in range(20): c.send(("k" * i, i, "v" * (20 - i)))
    c.close()

def fail(what: str) -> str: raise ValueError("not possible with " + what)

def main():
    for n in (0, 1, 7, 8, 9, 14, 15, 16, 17, 40, 5000):
        s = grown(n, "a\u0643"[n % 2:])
        t = (spawn echo(s)).join()
        u = (spawn twice(s)).join()
        s += "tail"
        assert t + "tail" == s and u == t + "|" + t + "|", n
        print(n, len(t), len(u), hash(t) == hash(s[:-4]))
    long = "some text that is longer than a few words"
    a, b = spawn maybe(None), spawn maybe(long[5:9])
    print(a.join(), b.join(), (spawn maybe(long[3:])).join())
    note = Note("the first note")
    note.body = long
    note.tags[long] = long[10:30]
    back = (spawn edit(note)).join()
    print(note.title, note.body, note.tags)
    print(back.title, back.body, back.tags, back.late)
    try: print(note.late)
    except AttributeError: print("still missing here")
    back.title += "!"
    print(back.title, back.late, (spawn edit(back)).join().title)
    shapes = [Shape.Named("dot", 1), Shape.Empty, Shape.Named(long, 2)]
    print([(spawn describe(s)).join() for s in shapes])

    c = Channel[str](3)
    t = spawn feed(c, 5)
    got = [s for s in c]
    t.join()
    print(len(got), got[15], got[16], got[49], all([len(got[i]) == i for i in range(50)]))
    d = Channel[str?](2)
    xs: list[str?] = [None, "", "x", None, long, long[1:17], long[1:16]]
    v = spawn feed_maybe(d, xs)
    n = 0
    while n < 7:
        x = d.recv()
        print(repr(x) if x is not None else "none", end=" ")
        n += 1
    v.join()
    print()
    e = Channel[tuple[str, int, str]](4)
    w = spawn feed_pairs(e)
    size = 0
    for k, i, x in e:
        assert k == "k" * i and x == "v" * (20 - i)
        size += len(k) + len(x)
    w.join()
    print(size)
    for what in ("this", "a much longer description of it"):
        try: print((spawn fail(what)).join())
        except ValueError as err: print(err)

    words = [grown(i % 23, "ab") + str(i) for i in range(2000)]
    made = parallel [w.upper() + w for w in words]
    print(made == [w.upper() + w for w in words], made[3], made[1999])
    counts = {w: i for i, w in enumerate(words)}
    total = 0
    parallel for i in range(2000):
        key = words[i][:]
        key += ""
        total += counts[key] + len(words[i].replace("a", "\u0643\u0644")) + hash(words[i] + words[0]) % 2 * 0
    print(total)
    try:
        parallel for i in range(100):
            if i == 77: raise KeyError("number " + str(i) + " of the hundred")
    except KeyError as err: print(err)
main()
