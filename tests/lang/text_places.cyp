# Texts in every place that can hold one, while garbage is made all the time: module variables, default arguments, enums, structs, tuples,
# environments, generators, dictionaries that grow, slices that outlive their text, texts with several owners
BASE = "the text of the module, which is long enough"
current = BASE[4:24]
short = "s"

struct Point:
    name: str
    x: int
    label: str? = None
struct Pair:
    a: Point
    b: Point

enum Token:
    Word(text: str)
    Number(n: int, text: str)
    Both(left: str, right: str?)
    End

class Tree:
    key: str
    left: Tree? = None
    right: Tree? = None
    def __init__(self, key: str): self.key = key
    def add(self, key: str):
        if key < self.key:
            if self.left is None: self.left = Tree(key)
            else: self.left.add(key)
        elif key > self.key:
            if self.right is None: self.right = Tree(key)
            else: self.right.add(key)
    def walk(self, out: list[str]):
        if self.left is not None: self.left.walk(out)
        out.append(self.key)
        if self.right is not None: self.right.walk(out)

def churn(n: int) -> int:
    t = 0
    for i in range(n):
        s = "garbage number " + str(i)
        t += len(s + s) + len([s, s[3:], s[:20]])
    return t

def greet(name: str = "somebody with a long name", end: str = "!") -> str: return "hello " + name + end
def set_current(s: str):
    global current, short
    churn(5)
    current += s
    short = current[-3:]

def tokens(line: str) -> list[Token]:
    out: list[Token] = []
    for w in line.split():
        if w.isdigit(): out.append(Token.Number(int(w), w))
        elif "-" in w:
            a, _, b = w.partition("-")
            out.append(Token.Both(a, b if b else None))
        else: out.append(Token.Word(w))
    out.append(Token.End)
    return out
def show(t: Token) -> str:
    match t:
        case Word(text): return text
        case Number(n, text): return f"{n}={text}"
        case Both(l, r): return f"{l}/{r}"
        case End: return "."

def pieces(s: str, n: int):
    at = 0
    while at < len(s):
        churn(1)
        yield s[at:at + n]
        at += n

def counter(prefix: str):
    names = [prefix]
    def step(s: str) -> str:
        nonlocal prefix
        churn(2)
        prefix += s
        names.append(prefix)
        return names[len(names) // 2]
    return step

def main():
    for i in range(6): set_current(chr(65 + i) * i)
    print(current, short, BASE[4:24] == current[:20])
    print(greet(), greet("x"), greet(end="?"), greet(BASE[:3], BASE[-6:]))

    ps = [Point("point " + str(i) * i, i) for i in range(5)]
    ps[1].label = ps[4].name[2:]
    ps[2].label = "short"
    churn(300)
    pair = Pair(ps[1], Point(ps[3].name + "+", -1))
    pair.b.label = pair.a.label
    print(ps[1:3], pair)
    print(Point("a" * 20, 1) == Point("a" * 19 + "a", 1), ps[1] == ps[2])

    ts = tokens("one 22 three-four five- 666666666666666666 a-considerably-longer-word seventeen-letters")
    churn(300)
    print(" ".join([show(t) for t in ts]), ts[0], ts[3])

    kept: list[str] = []
    for i in range(300):
        big = ("line " + str(i) + ";") * 40
        kept.append(big[i:i + 17 + i % 9])          # keeps some of the bytes of a text that nobody else has any more
        kept.append(big[i % 7:i % 7 + 15 + i % 2])
    churn(300)
    print(all([kept[2 * i] == (("line " + str(i) + ";") * 40)[i:i + 17 + i % 9] for i in range(300)]), kept[2], kept[599])

    d: dict[str, str] = {}
    source = " ".join([str(i * i) + "-" + str(i) for i in range(4000)])
    for w in source.split(" "): d[w] = w[::-1]
    churn(100)
    print(len(d), d["9-3"], d["15992001-3999"], sum([1 for k in d if d[k][::-1] == k]))
    root = Tree(source[5000:5020])
    for k in d: root.add(k + k)
    out: list[str] = []
    root.walk(out)
    print(len(out), out[0], out[-1], out == sorted(out))

    a = "a growing text with"
    b = a
    c = a
    log: list[str] = []
    for i in range(40):
        a += "a" + str(i)
        b += "b" + str(i)
        if i % 10 == 0: c = a
        log.append(c + "|" + b[-6:])
        churn(3)
    print(a[-12:], b[-12:], c[-12:], log[7], log[39][-20:], len(a), len(b))
    print([p for p in pieces("pieces of a text that is cut while it is walked over", 11)])
    f = counter("name")
    print([f("-" + str(i) * i) for i in range(6)])
    t3 = (BASE[10:30], 7, ("inner " + BASE[1:12], None if len(BASE) < 9 else BASE[2:19]))
    churn(300)
    print(t3, t3[2][0])
    try:
        try: raise KeyError(BASE[4:30] + str(churn(200)))
        except KeyError as e:
            churn(300)
            raise RuntimeError("again: " + str(e)) from e
    except RuntimeError as e: print(e)
main()
