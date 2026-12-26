# Texts of every length around the border between short and long ones (15 and 16 bytes), of all kinds of characters and built in different
# ways: every operation has to give what CPython gives, wherever the bytes of a text come from.
def fold(h: int, s: str) -> int:
    for c in s: h = (h * 31 + ord(c)) % 1000000007
    return (h * 31 + len(s) + 7) % 1000000007

LETTERS = "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
KINDS = [LETTERS, "a b\tc\nd  e\r\nf\x0bg h\x1ci j", "x\u00e9\u00c9y\u00dfz\u03a3a\u03c3 \u0130", "\u0645\u0631\u062d\u0628\u0627 \u0628\u0643\u0645 \u0661\u0662\u0663",
         "a\U0001f600b\u20acc\U00010400\ufb01", "0012-34_5.6e7+", "aaaaabaaaabaaab", " \u00a0\u2003 \u2028x\u0085y  ", "\x00a\x00\x00b\x7f\x01"]

# The same text built in five ways
def built(kind: str, n: int, way: int) -> str:
    if way == 0:
        parts: list[str] = []
        for i in range(n): parts.append(kind[i % len(kind)])
        return "".join(parts)
    if way == 1:
        s = ""
        for i in range(n): s += kind[i % len(kind)]
        return s
    whole = kind * (n // len(kind) + 2)
    if way == 2: return whole[:n]
    if way == 3: return ("<" + whole)[1:n + 1]
    return (whole[:n // 2] + whole[n // 2:n]).encode().decode()

def unary(k: int, s: str) -> str:
    if k == 0: return s.upper()
    if k == 1: return s.lower()
    if k == 2: return s.title()
    if k == 3: return s.capitalize()
    if k == 4: return s.replace("\u03a3", "S").swapcase()
    if k == 5: return s.strip() + "|" + s.lstrip() + "|" + s.rstrip()
    if k == 6: return repr(s)
    if k == 7: return s[::-1] + s[::2] + s[1::3] + s[-1:] + s[:-1] + s[5:9] + s[-9:-3]
    if k == 8: return str([s.isdigit(), s.isalpha(), s.isalnum(), s.isspace(), s.isupper(), s.islower(), s.isascii(), s == "", bool(s)])
    if k == 9: return str(s.split())
    if k == 10: return str(s.splitlines())
    if k == 11: return s.zfill(20) + s.ljust(17, "*") + s.rjust(14, "\u20ac") + s.center(18) + s.center(19, ".")
    if k == 12: return str(s.split(" ", 2)) + str(s.rsplit(" ", 1)) + str(s.partition(" ")) + str(s.rpartition("a"))
    if k == 13: return s.replace("a", "") + s.replace("", "-") + s.replace("a", "\u20ac", 2) + s.replace(" ", "a")
    if k == 14: return f"{s}{s:.3}{s:>18}{s!r:<20}{s:*^17.5}"
    if k == 15: return str(len(s)) + str([ord(c) for c in s])
    if k == 16: return s * 3 + s * 0 + s * 1
    if k == 17: return s.expandtabs(4) + str(s.encode())
    if k == 18: return "".join(sorted(s)) + str(s.count("a") + s.count(""))
    if k == 19: return s + s + "x" + s
    # constants as arguments, for which the compiler has shorter ways
    if k == 20: return str([s.endswith("a"), s.endswith("bc"), s.endswith("\u0645"), s.endswith("defghijklmnopqr"), s.endswith(""), s.endswith("ab\x00")])
    if k == 21: return str([s.startswith("ab"), s.startswith("\u0645\u0631"), s.startswith("a"), "a" in s, " " in s, "\x00" in s, "\u0645" in s, "ab" in s])
    if k == 22: return s.replace("a", "b") + s.replace("a", "\u0645") + s.replace("b", "bb", 1) + s.replace("\x00", "0")
    if k == 23: return s.strip("a") + "|" + s.lstrip(" ") + "|" + s.rstrip("\n") + "|" + s.strip("ab ") + "|" + s.strip("\u0645")
    if k == 24: return str(s.split("a")) + str(s.split(" ", 1)) + str(s.split(None, 1)) + str(s.split(None, 0)) + str(s.split("a", 0)) + str(s.split("ab"))
    if k == 25: return str(list(s)) + str(sorted(s)) + "".join([c for c in s if c != "a"]) + str([c * 2 for c in s])
    return str([s[:3] == "abc", s[0:1] == "a", s[-2:] == "00", s[:1] in "aeiou", s == "a", s == "abcdefghijklmnop", s != "abc"])

def binary(s: str, t: str) -> str:
    out = [s == t, s != t, s < t, s <= t, s > t, t in s, s.startswith(t), s.endswith(t), s is None]
    nums = [s.find(t), s.rfind(t), s.count(t), s.find(t, 3), s.find(t, -4)]
    more = s.removeprefix(t) + "|" + s.removesuffix(t) + "|" + s.strip(t) + "|" + s.replace(t, "#") + "|" + t.join([s, s])
    cut = str(s.split(t)) if t else "none"
    return str(out) + str(nums) + more + cut + s + t

def main():
    texts: list[str] = []
    for kind in KINDS:
        for n in (0, 1, 2, 3, 7, 8, 9, 13, 14, 15, 16, 17, 18, 31, 33):
            for way in range(5): texts.append(built(kind, n, way))
    print(len(texts), len(set(texts)))
    for k in range(27):
        h = 0
        for s in texts: h = fold(h, unary(k, s))
        print("unary", k, h)
    counts: dict[str, int] = {}
    for i, s in enumerate(texts): counts[s] = counts.get(s, 0) + i
    h = 0
    for s in counts: h = fold(h, s + str(counts[s]))
    print("keys", len(counts), h)
    print("order", fold(0, "|".join(sorted(texts))), fold(1, min(texts) + max(texts)))
    some = texts[2::11]
    h = 0
    for s in some:
        for t in some[::3]: h = fold(h, binary(s, t))
    print("binary", h)
    for s in some:
        for lo in range(-20, 21, 5):
            for hi in (-17, -1, 0, 3, 16, 40):
                h = fold(h, s[lo:hi] + s[lo:] + s[:hi] + s[lo:hi:2] + s[hi:lo:-3])
    print("slices", h)
    for s in some:
        for i in (-40, -16, -2, -1, 0, 1, 14, 15, 16, 32):
            try: h = fold(h, s[i])
            except IndexError: h = (h * 31 + 5) % 1000000007
        try: h += int(s)
        except ValueError: h += 1
        try: h += int(float(s) * 1000)
        except ValueError: h += 2
        except OverflowError: h += 3
        h %= 1000000007
    print("one character, numbers", h)

# A text that grows stays what it was for everybody who has an older version
def growing():
    a = "0123456789"
    olds: list[str] = []
    for i in range(60):
        a += chr(97 + i % 26)
        olds.append(a)
        b = a
        b += "B"
        c = a
        c += "\u0643"
        d = a + "D"
        olds.append(b)
        olds.append(c)
        olds.append(d)
    for i in range(0, 60, 7): print(olds[4 * i], olds[4 * i + 1], olds[4 * i + 2], olds[4 * i + 3])
    s = "x"
    for i in range(20): s = s + "," + str(i) + (":" if i % 3 == 0 else "")
    print(s, len(s))
    t = "ab"
    for i in range(6): t += t
    print(t, len(t))
    u = "start of a text"
    v = u
    for i in range(4):
        u = u + str(i) + u[:2] + v      # reads itself on the right side as well
        v = v + "."
        v = "<" + v + ">"
    print(u, v)

class Entry:
    name: str
    note: str | None = None
    def __init__(self, name: str): self.name = name

def optional(n: int) -> str | None:
    if n % 3 == 0: return None
    return "v" * n

def make_adder(first: str):
    total = first
    def add(more: str) -> str:
        nonlocal total
        total += more
        return total
    return add

def words(text: str):
    word = ""
    for c in text:
        if c == " ":
            yield word
            word = ""
        else: word += c
    yield word

def places():
    entries = [Entry("n" * i) for i in range(12, 19)]
    for i, e in enumerate(entries):
        if i % 2: e.note = e.name + "!"
        if e.note is not None: e.note += "?"
        e.name += "\u00e9"
    print([(e.name, e.note) for e in entries])
    e = entries[0]
    try: print(e.late)
    except AttributeError: print("no attribute")
    e.late = "now it is there"
    e.late += " and longer"
    print(e.late, optional(0), optional(16), optional(2), [optional(i) for i in range(5)])
    add = make_adder("start")
    for i in range(5): add(" piece " + str(i))
    print(add("."))
    print(list(words("a bb cccccccccccccccccc  \u0645\u0631\u062d\u0628\u0627 d")))
    pairs = {("k" * i, i): "v" * (i * 5) for i in range(5)}
    print(pairs, pairs[("kk", 2)], ("kkkk", 4) in pairs, {"a" * 15, "a" * 16, "a" * 15} == {"a" * 16, "a" * 15})
    x, y = "left side of it", "right side of it"
    x, y = y, x
    print(x, y, x if len(x) > len(y) else y)
    try: raise ValueError("a message that is long: " + x)
    except ValueError as err: print(err, str(err) == "a message that is long: " + x)

def kind_of(s: str) -> int:
    match s:
        case "": return 0
        case "one": return 1
        case "fifteen letters": return 2
        case "sixteen letters!": return 3
        case "a text of more than twenty letters" | "two": return 4
        case "\u0645\u0631\u062d\u0628\u0627": return 5
        case _: return 6

main()
growing()
places()
print([kind_of(s) for s in ["", "one", "two", "fifteen letters", "sixteen letters!", "a text of more than twenty letters", "\u0645\u0631\u062d\u0628\u0627", "on", "onee", "sixteen letters?"]])
print([c in "aeiou" for c in "abce"], "" in "aeiou", "ei" in "aeiou", "ea" in "aeiou", "\u0645" in "aeiou", [s.startswith("fifteen") for s in ["fifteen", "fiftee", "fifteen letters and more", ""]])
print("exactly fifteen" == "exactly " + "fifteen", hash("exactly fifteen") == hash("exactly " + "fifteen"), hash("a" * 40) == hash("a" * 39 + "a"))
