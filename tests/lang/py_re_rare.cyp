# Searches that look for something rare inside of a match, and sets that also mean characters behind ASCII ((?i)s, \d, \w), in texts with and without such
# characters: the same matches as in CPython, for patterns that are put together from pieces by chance
import re

class Dice:
    state: int = 7
    def __init__(self, seed: int): self.state = seed
    def next(self, n: int) -> int:
        self.state = (self.state * 1103515245 + 12345) % 2147483648
        return (self.state >> 8) % n

PIECES = ["\\d+", "\\.", "\\w+", "@", "35", "[a-c.]+", "[^@ ]*", "(?:ab|c)", "x{2}", "x{2,3}", "a?", "s", "k", " ", "\\b", "=[^&\\s]+", "(b+)", "\\d{1,2}", "/",
    "[a-z]+?", "(?:a.)+", ".*", "\\s", "[0-9.]{5}", "(?:x@)?", "\\W", "$", "^", "(?:[ab]@){2}", "[\u00e4a]"]
WORDS = ["a", "b", "ab", "c", "x", "xx", "xxx", "s", "S", "k", "K", "@", ".", ".35", "35", "1", "27", "192.168.1.35", " ", " ", "\n", "=", "&", "/", "a.b@c.x", "zz", "ababab", "x@", "a@b@", "9.9.9."]
FOREIGN = ["\u017f", "\u212a", "\u0663", "\u00e4", "\u20ac", "\U0001f600"]

def text(d: Dice, n: int, foreign: bool) -> str:
    out: list[str] = []
    for _ in range(n): out.append(FOREIGN[d.next(len(FOREIGN))] if foreign and d.next(9) == 0 else WORDS[d.next(len(WORDS))])
    return "".join(out)

def look(p: str, s: str) -> str:
    r = re.compile(p)
    n, sum1, first = 0, 0, ""
    for m in r.finditer(s):
        if n == 0: first = repr(m.group())
        n += 1
        sum1 = (sum1 * 31 + m.start() * 7 + m.end()) % 1000003
    m = r.search(s, len(s) // 3)
    return f"{n} {sum1} {first} {m.span() if m else (-1, -1)} {len(r.sub('<>', s))} {len(r.split(s))}"

d = Dice(4711)
texts = ["", "@", ".35", "1.2.3.35", "a@b.cd", "a@b@c.de x@y.zz"]
for k in range(10): texts.append(text(d, 3 + k * k, k % 3 == 2))
for p in ["\\d+\\.\\d+\\.\\d+\\.35", "[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}", "(?i)bot|scanner|spider|k", "\\w+@", "[ab]+@\\w", "\\d+:1[3-7]", "[^ ]+=", "(\\w)+\\.(\\d+)", "\\d{3}\\.",
        "[ab@]+@[ab]", "(?:\\w+@)+x", "\\w*@\\w*\\b", "(?m)^.*35$", "(?i)[a-z]+@K", "[a-z.]+?@", "\\w+(?=@)", "(\\w+)@\\1"]:
    for s in texts: print(p, look(p, s))
for k in range(400):
    p = ("(?i)" if d.next(4) == 0 else "") + "".join([PIECES[d.next(len(PIECES))] for _ in range(1 + d.next(5))])
    if d.next(6) == 0: p += "|" + PIECES[d.next(len(PIECES))] + PIECES[d.next(len(PIECES))]
    out: list[str] = []
    try:
        for i in range(3): out.append(look(p, text(d, 5 + d.next(60), i == 2)))
    except re.error: out.append("error")
    print(k, ascii(p), ascii("; ".join(out)))

# Long texts: the vectors, the rows around a rare place, many places for nothing, one line without an end
long = "".join([f"{i % 256}.{i % 9}.{i % 7} user{i}@site{i % 5}.com code={i * 7 % 100}.35 SCANNER\n" for i in range(3000)])
for p in ["\\d+\\.\\d+\\.\\d+\\.35", "\\w+@[a-z0-9]+\\.com", "(?i)scanner|kilo", "\\d\\d\\d\\d", "\\d+\\.35", "[^@]+@", "[0-9.]+ user\\d*7@", "\\w+@zzz", "(?i)s\\w+3"]:
    print(p, look(p, long), look(p, long.replace("\n", "_").replace(" ", "_")), look(p, long[:999] + "\u017f" + long[999:]), look(p, "1234567890" * 500), look(p, "a@" * 3000))
