# out = [], out.append(x), "".join(out): lists that become the text itself (cgen/pieces.rs), and lists that must stay lists
def plain(n: int) -> str:
    out = []
    for k in range(n): out.append(str(k))
    return "".join(out)
def lines(n: int, end: str) -> str:
    rows: list[str] = []
    for k in range(n):
        if k % 3 == 1: rows.append("")
        elif k % 3 == 2: rows.append(f"{k:>4}|{k * 1.5}|é日")
        else: rows.append("a row that is longer than fifteen bytes")
    rows.append(end)
    return "\n".join(rows)
def write(tree: list[int], out: list[str], deep: int):
    out.append("(")
    if deep > 0:
        for t in tree:
            out.append(" " * deep)
            write(tree, out, deep - 1)
            out.append(f"<{t}>")
    out.append(")")
def tree(deep: int) -> str:
    out = []
    write([1, 22], out, deep)
    return "".join(out)
def begin(first: str) -> list[str]:
    out = []
    out.append(first)
    return out
def again(n: int) -> list[str]:
    found = []
    for k in range(n):
        parts = []
        for j in range(k): parts.append(chr(97 + j) * j)
        found.append("-".join(parts))
    return found
def itself() -> str:
    out = []
    for k in range(4): out.append("<" + "".join(out) + ">")
    out.append("".join(out))
    return "".join(out) + "|" + "".join(out)
def other_name(n: int) -> str:
    a = []
    b = a
    for k in range(n):
        a.append("x")
        b.append("y")
    return ",".join(b)
def raising(n: int) -> str:
    out = []
    for k in range(4):
        try: out.append(f"{k}:{6 // (k - n)};")
        except ZeroDivisionError: out.append("zero;")
    return "".join(out)
def one_of(which: bool) -> str:
    a, b = [], []
    a.append("a")
    b.append("b")
    c = a if which else b
    c.append("c")
    return "".join(a) + "/" + "".join(b)
def two_joins() -> str:
    out = []
    for w in ("one", "two", "three"): out.append(w)
    return " ".join(out) + "|" + ", ".join(out)
def looked_at() -> str:
    out, more, last, some = [], [], [], []
    for w in ("one", "two"):
        out.append(w)
        more.append(w)
        last.append(w)
        if not some: some.append(w)
    return f"{len(out)} {''.join(out)} {more} {''.join(more)} {last[-1]} {''.join(last)} {''.join(some)}"
def grows(out: list[str]):
    out.append("+")
    if len(out) < 3: grows(out)
def outside() -> str:
    out = []
    grows(out)
    return "".join(out)
class Writer:
    def __init__(self): self.out: list[str] = []
    def put(self, s: str): self.out.append(s)
    def text(self) -> str: return "".join(self.out)
    def into(self, out: list[str], n: int):
        for k in range(n): out.append(f"[{k}]")
class Loud(Writer):
    def into(self, out: list[str], n: int): out.append("LOUD")
def method(w: Writer) -> str:
    out = []
    w.into(out, 3)
    out.append(".")
    return "".join(out)
def closure() -> str:
    out = []
    def put(s: str): out.append(s)
    put("a")
    put("b")
    return "".join(out)
def numbers(n: int):
    out = []
    for k in range(n):
        out.append(str(k))
        yield "".join(out)
def maybe(n: int) -> str:
    if n > 1: out = []
    else: out = ["start"]
    out.append("x")
    return "".join(out)
page = []
def add(s: str): page.append(s)
print(plain(0) == "", plain(1), plain(30), len(plain(5000)))
print(lines(0, ""), lines(0, "x"), repr(lines(1, "")), lines(7, "end"), len(lines(700, "é")))
print(tree(0), tree(3), len(tree(8)))
first = begin("first")
first.append(" second")
print("".join(first), again(7))
print(itself(), other_name(3), raising(2), raising(9), one_of(True), one_of(False))
print(two_joins(), looked_at(), outside())
w = Writer()
w.put("a")
w.put("b")
print(w.text(), method(w), method(Loud()), closure(), list(numbers(4)), maybe(1), maybe(2))
for k in range(300): add(f"{k},")
add("the end")
print(len("".join(page)), "".join(page)[-20:])
long = "0123456789" * 50
parts = []
for k in range(100):
    parts.append(long[:k])
    parts.append("é" * (k % 5))
text = "::".join(parts)
print(len(text), text.count("é"), text.count("::"), text[1000:1040])
print("".join([]) == "", "x".join([str(k) for k in range(5)]))
# how many pieces there are: a counter next to the text
def words(s: str) -> list[str]:
    word, all = [], []
    for c in s + " ":
        if c.isalnum(): word.append(c)
        elif word:
            all.append("".join(word))
            word = []
        if not word: all.append("|")
        if len(word) == 3: word.append("...")
    return all
def empty_pieces(n: int) -> str:
    out = []
    for k in range(n): out.append("")
    return f"{len(out)} {bool(out)} {'some' if out else 'none'} {'-'.join(out)!r} {'yes' if not out else 'no'}"
def counted_far(out: list[str]) -> int: return len(out)
def far_count() -> str:
    out = []
    out.append("a")
    n = counted_far(out)
    return f"{n}{''.join(out)}"
print(words("the quick  brown fox, é1 x"), empty_pieces(0), empty_pieces(1), empty_pieces(4), far_count())
# slices go into the text without an object of their own: every kind of bounds, texts that are not ASCII
def slices(s: str, a: int, b: int) -> str:
    out = []
    out.append(s[a:b])
    out.append(s[a:])
    out.append(s[:b])
    out.append(s[:])
    out.append(f"<{s[a:b]}{s[-3:]}>")
    return "/".join(out)
def cut(out: list[str], s: str, a: int, b: int):
    if a < 3: cut(out, s, a + 1, b)
    out.append(s[a:b])
    out.append(s[b:])
def far_slices(s: str) -> str:
    out = []
    cut(out, s, -4, 9)
    return ".".join(out)
for s in ("", "short", "exactly fifteen", "sixteen bytes ok", "a longer text that is somewhere in memory", "zwölf Bären é日本 and more than that"):
    print(slices(s, 0, 4), slices(s, 2, 100), slices(s, -5, -1), slices(s, 7, 3), slices(s, 90, 99), far_slices(s))
# bounds that are computed and may raise, in a list that several functions fill
def put(out: list[str], s: str, xs: list[int], k: int):
    if k > 0: put(out, s, xs, k - 1)
    out.append(s[xs[k] % 5:xs[k + 1] // 2])
    out.append(s[-xs[k]:len(s) - xs[k + 1] % 3])
def computed(s: str, k: int) -> str:
    out = []
    put(out, s, [3, 14, 5, 26, 8], k)
    return "|".join(out)
print(computed("a text of some length, and more", 3), computed("né日", 2))
try: print(computed("abc", 4))
except IndexError as e: print("IndexError", e)
