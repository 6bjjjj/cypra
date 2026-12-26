# A text that grows by several pieces at once: every round costs what the new pieces cost, wherever the text is kept. With a copy of the
# whole text in every round this program would move more than a thousand gigabytes. (CPython prints the same, after ten minutes.)
from dataclasses import dataclass, field

N = 200_000

@dataclass
class Report:
    out: str = ""
    rows: list[str] = field(default_factory=lambda: ["", "x"])

    def add(self, i: int):
        self.out += str(i) + " "

    def spelled_out(self, i: int):
        self.out = self.out + "<" + str(i) + ">"

    def row(self, i: int):
        self.rows[1] += f"{i}" + "," + "é"

def check(name: str, s: str):
    print(name, len(s), s[:12], s[-14:])

def in_local():
    s = ""
    for i in range(N): s += str(i) + " "
    check("local", s)
    s = "é"
    for i in range(N): s = s + str(i) + "ü"
    check("spelled out", s)
    s = ""
    word = "word"
    for i in range(N): s += word + " " + word
    check("words", s)
    s = ""
    i = 0
    while i < N:
        s = s + word + ("." if i % 2 else ",") + f"{i:03}"
        i += 1
    check("while", s)

def passed(s: str, n: int) -> str:
    for i in range(n): s = s + "(" + str(i) + ")"
    return s

def in_objects():
    r = Report()
    for i in range(N):
        r.add(i)
        r.spelled_out(i)
        r.row(i)
    check("field", r.out)
    check("element", r.rows[1])
    d = {"a": "", "b": "1"}
    for i in range(N): d["b"] = d["b"] + str(i) + ";"
    for i in range(N): d["a"] += str(i) + ";"
    check("value", d["b"])
    check("value", d["a"])
    lines = [""]
    for i in range(N): lines[-1] += str(i) + "\n" + str(-i)
    check("last", lines[-1][-30:].replace("\n", "|"))

# The value in front is taken first, and what was read before stays what it was.
def order():
    seen: list[str] = []
    r = Report("a")
    def grow(t: str) -> str:
        r.out += t + "!"
        seen.append(r.out)
        return t.upper()
    for i in range(6):
        old = r.out
        r.out = r.out + grow("b") + grow("c")
        print(old, r.out, seen[-1])
        seen.append(old)
    print(len(seen), seen[-1], max(map(len, seen)))
    t = "0123456789" * 30
    u = t
    v = t
    for i in range(50):
        u = u + "u" + str(i)
        v = v + str(i) + "v"
        w = u + "w" + str(i)
        u = w if i % 7 == 3 else u
        t += "t" + "" + "t"
    print(len(t), len(u), len(v), t[-3:], u[-9:], v[-9:], t[:300] == u[:300] == v[:300], hash(u) == hash(u + "" + ""))

text = ""
other = "é"
for i in range(N):
    text += str(i) + ", "
    other = other + "-" + str(i) + "-"
check("module", text)
check("module", other)
in_local()
check("parameter", passed("start", N))
in_objects()
order()
