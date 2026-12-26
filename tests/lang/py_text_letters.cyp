# Texts that grow by a character or a short word at a time: the end of a buffer, characters behind ASCII, and two texts that go on from the same beginning
def letters(s: str, times: int) -> str:
    out = ""
    for _ in range(times):
        for c in s: out += c
    return out

def check(s: str) -> str: return f"{len(s)} {len(s.encode())} {hash(s) == hash(''.join([c for c in s]))} {s[:20]!r} {s[-20:]!r} {s.count('a')}"

for t in ("a", "ab", "h\u00e9llo", "\u20ac", "a\U0001f600b", "", "0123456789abcde", "0123456789abcdef"):
    for n in (0, 1, 15, 16, 17, 100, 1000): print(ascii(t), n, ascii(check(letters(t, n))))

# every length around the ends of the buffers, with pieces of every length
for k in range(17):
    piece = "abcdefghijklmnopq"[:k]
    s = ""
    sizes = 0
    for i in range(300):
        s += piece
        if s != piece * (i + 1): print("wrong", k, i)
        sizes += len(s)
    print(k, sizes, s[-5:])

# the old text stays as it is, whoever writes behind it
base = letters("xyz", 50)
one = base
two = base
three = base + "!"
for i in range(200):
    one += "1"
    two += "22"
    if i % 50 == 0: three += "\u00fc"
    else: three += "3"
print(len(base), base == "xyz" * 50, one == "xyz" * 50 + "1" * 200, two == "xyz" * 50 + "22" * 200, len(three), three.count("\u00fc"), three.count("3"))
older: list[str] = []
s = "start of the text: "
for i in range(100):
    older.append(s)
    s += chr(97 + i % 26)
    if i % 10 == 3: s += older[i // 2]
print(len(s), sum([len(x) for x in older]), all([s.startswith(x) for x in older]), s[-30:])
class Page:
    text: str = ""
page = Page()
table = {"k": ""}
rows = ["", ""]
for i in range(500):
    page.text += "<"
    table["k"] += "ab"
    rows[i % 2] += str(i)
    page.text += page.text[-1:]
print(len(page.text), len(table["k"]), len(rows[0]), rows[1][-9:], hash(page.text) == hash("<" * 1000), {page.text: 1}["<" * 1000])

# s += t[i]: from texts of every kind, from the text itself, with places behind the end
def pick(t: str, places: list[int]) -> str:
    out = ""
    for i in places: out += t[i]
    return out
for t in ("0123456789", "0123456789abcdefghijklmnopq", "h\u00e9llo w\u00f6rld, 16 and more", "a\u20ac"):
    print(ascii(pick(t, [i % len(t) - (len(t) if i % 3 == 0 else 0) for i in range(200)])))
    try: print(ascii(pick(t, [0, 1, len(t)])))
    except IndexError as e: print("IndexError", e)
    try: print(ascii(pick(t * 9, [0] * 300 + [-len(t) * 9 - 1])))
    except IndexError as e: print("IndexError", e)
s = "abcdefghijklmnopqrstuvwxyz"
for i in range(3000): s += s[i]
print(len(s), s[2990:], s.count("q"))
for i in range(40): s += s[-1] + s[i * 7]
print(s[-60:])

# strip of short and long texts with every white space of ASCII and some behind it
SPACES = [" ", "\t", "\n", "\x0b", "\x0c", "\r", "\x1c", "\x1d", "\x1e", "\x1f", "\x00", "\x08", "\x0e", "\x1b", "!", "\x7f", "\u0085", "\u00a0", "\u2003"]
for core in ("", "x", "a b", "FIRST_NAME12345", "sixteen letters!", "a longer text with more words", "\u00e9t\u00e9"):
    row: list[str] = []
    for i, a in enumerate(SPACES):
        for b in (SPACES[(i * 5 + 3) % len(SPACES)], a * 3, ""):
            t = a + b + core + b + a
            row.append(f"{len(t.strip())}.{len(t.lstrip())}.{len(t.rstrip())}.{t.strip() == core}.{hash(t.strip()) == hash(core)}")
    print(ascii(core), " ".join(row))
