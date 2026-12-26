# Texts that grow piece by piece: the variable lives in a buffer, and nobody may notice

def letters(n: int) -> str:
    w = ""
    for i in range(n):
        w += chr(ord("a") + i % 26)
    return w

def prefixes(n: int) -> list[str]:      # every value is kept
    out: list[str] = []
    s = ""
    for i in range(n):
        s += chr(ord("a") + i % 26)
        out.append(s)
    return out

def fields(line: str) -> list[str]:     # starts again and again
    out: list[str] = []
    cur = ""
    quoted = False
    for c in line:
        if c == '"': quoted = not quoted
        elif c == "," and not quoted:
            out.append(cur)
            cur = ""
        else: cur += c
    out.append(cur)
    return out

def looks(n: int):                      # reads in between
    s = ""
    seen: dict[str, int] = {}
    names = {"ab", "abc", "x"}
    hits = 0
    while len(s) < n:
        s += "abc"[len(s) % 3]
        if s in names: hits += 1
        if s == "abcab": hits += 100
        if s != "abcab" and s[-1] == "c": hits += 1000
        if "ca" in s: hits += 10000
        if s.endswith("bc") and s.startswith("ab"): hits += 100000
        if s > "abcabc": hits += 1000000
        seen[s] = seen.get(s, 0) + 1
        seen[s] = seen.get(s, 0) + 1
        if s and not s.isdigit(): hits += ord(s[0]) + ord(s[-1]) + s.count("a") + s.find("b")
    print(hits, sorted(seen.items())[:4], s, len(s), repr(s))
    print(f"{s}|{s:>12}|{s!r}", s, s + "!", "!" + s, s * 2, s[1:3], s.upper(), [s, s], (s, 1))

def unicode_growth():
    s = ""
    total = 0
    for i in range(400):
        s += chr(0x5d0 + i % 27) if i % 3 == 0 else "x" if i % 3 == 1 else chr(0x1F600 + i % 50)
        total += len(s)
        assert s[-1] == s[len(s) - 1]
    print(len(s), total, s[:12], s[-3:], s[200], len(s.encode()))

def self_reference():
    s = "ab"
    for _ in range(4):
        s += s
        s += s[0] + s[-1]
        s = s + s[1] + s
        s = "<" + s + ">"
        s = f"{s}{len(s)}"
    print(len(s), s[:30], s[-30:])

def half_values():                      # an exception in the middle of an operand leaves the old value
    d = {"a": "1", "b": "2"}
    s = ""
    for k in ["a", "x", "b", "y", "a"]:
        try:
            s += k + d[k] + ";"
        except KeyError as e:
            s += f"?{k}"
        try:
            s += f"<{k}{int(d[k]) // (int(d[k]) - 1)}>"
        except ZeroDivisionError:
            s += "/0"
        except KeyError:
            s = s + "-"
    print(s)

def reset_and_shared():
    a: list[str] = []
    s = ""
    for r in range(6):
        for i in range(120): s += str(i)
        a.append(s)
        t = s
        t += "tail"
        s += "x"
        assert t[:-4] == s[:-1]
        if r % 2: s = ""
        else: s = s[:7]
        a.append(t)
    print([len(x) for x in a], a[0][:20], a[3][-10:], a[-1][-10:])

def from_long(base: str):
    out: list[str] = []
    for k in range(5):
        s = base
        s += str(k)
        s += "."
        out.append(s)
        base += "b"
        base += str(k)
    print([x[-6:] for x in out], [len(x) for x in out], base[-12:], len(base))

def join_forms(xs: list[int]):
    sep = "; "
    print(",".join([str(x) for x in xs]), "".join(chr(97 + x) for x in xs), sep.join([f"{x}={y}" for x in xs if x % 2 for y in range(x)]))
    print(sep.join([]), "|".join([str(x) for x in xs if x > 100]), "|".join([str(xs)]), "+".join(["a", "b"]), "-".join("xyz"))
    line = "start:"
    for x in xs: line += ",".join([str(x), "k"]) + sep.join(str(y) for y in range(x)) + ("!" if x % 2 else "?")
    print(line)
    print("[" + ", ".join([("<" + ",".join([str(i * j) for j in range(3)]) + ">") for i in range(3)]) + "]")

class Page:
    def __init__(self):
        self.text = ""
        self.parts = ["", ""]
    def add(self, x: str, n: int):
        self.text += f"{x}={n};"
        self.text = self.text + x + "\n"
        self.parts[n % 2] += x + str(n)

def numbers():
    s = ""
    for i in range(3):
        s += str(i)
        s += str(-i * 10 ** 12)
        s += str(i / 4) + repr(i % 2 == 0) + repr("q" * i)
        s += f"{i:03d}|{i / 3:.3f}|{'ab':>4}|"
    print(s)

def while_and_breaks(text: str) -> str:
    i = 0
    word = ""
    best = ""
    while True:
        if i >= len(text): break
        c = text[i]
        i += 1
        if c == " ":
            if len(word) > len(best): best = word
            word = ""
            continue
        if c == ".":
            word += "<end>"
            break
        word += c
    else:
        word += "never"
    return best + "/" + word

def nested(depth: int) -> str:
    s = "("
    for i in range(depth): s += nested(i) + ","
    return s + ")"

def optional(n: int) -> str:
    s = "-"
    if n > 1: s += "a"
    if n > 2: s += "b"
    if n > 3: s += "c"
    return s

print(letters(0) == "", letters(1), letters(7), letters(8), letters(23), letters(24), letters(60))
print(len(letters(1000)), letters(1000)[990:], letters(1000) == letters(1000), hash(letters(40)) == hash(letters(40)))
p = prefixes(700)
print(len(p), p[0], p[5], p[30], len(p[699]), p[699].startswith(p[300]), all(len(x) == i + 1 for i, x in enumerate(p)), p[600][-5:], p[400][-5:])
print(fields('a,"b,c",,dd,"" x,'), fields(""))
looks(9)
unicode_growth()
self_reference()
half_values()
reset_and_shared()
from_long("0123456789" * 80)
from_long("")
join_forms([3, 1, 4, 1, 5])
page = Page()
for k in range(4): page.add("n" + str(k), k)
print(page.text, page.parts)
numbers()
print(while_and_breaks("one three  fourteen five. six"), while_and_breaks(""), while_and_breaks("a b"))
print(nested(4))
print([optional(k) for k in range(5)])

# variables of the module itself
total = ""
for i in range(300):
    total += f"{i},"
    if i % 100 == 99: print(len(total), total[-8:])
copy = total
total += "end"
print(len(copy), len(total), copy == total[:-3], total.split(",")[-1])
try:
    for i in range(5):
        total += str(10 // (3 - i)) + "."
except ZeroDivisionError:
    total += "!"
print(total[-12:])
