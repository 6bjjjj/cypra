# Patterns put together from pieces by chance, with conditions, groups that look ahead and back, flags, and searches that begin and end inside of the text; then one
# rare character at every place around the ends of the vectors. The same matches as in CPython
import re

class Dice:
    state: int = 7
    def __init__(self, seed: int): self.state = seed
    def next(self, n: int) -> int:
        self.state = (self.state * 1103515245 + 12345) % 2147483648
        return (self.state >> 8) % n

PIECES = ["\\d+", "\\.", "\\w+", "@", "35", "[a-c.]+", "[^@ ]*", "(?:ab|c)", "x{2}", "x{2,3}", "a?", "s", "k", " ", "\\b", "\\B", "=[^&\\s]+", "(b+)", "\\d{1,2}", "/",
    "[a-z]+?", "(?:a.)+", ".*", "\\s", "[0-9.]{5}", "(?:x@)?", "\\W", "$", "^", "(?:[ab]@){2}", "[\u00e4a]", "\\Z", "\\A", "(?=@)", "(?!x)", "(?<=a)", "(?<!@)", "@{0}", "@{0,2}", "@{3,}",
    "(?:@|~)", "[@~]", "~", "~{1}", "(?:~x?){2,3}", "(?:\\b){1}", "(?:)", "()", "\\n", "[\\s\\S]", "[^~]+", "[^\\w]+", "\\D+", "\\S+", "(?i:k)", "(?i:S~)", "(?s:.)", "\u017f", "\u20ac?", "\\x00", "[\\x00-\\x1f]", "(?P<n>~)", "\\S{4}", "\\S{5}", "(?:a|~b|c~)", "\\~\\w*\\~", "\\w*?~", "(?:.~)?", "Q", "[Q-S]", "q{4}"]
WORDS = ["a", "b", "ab", "c", "x", "xx", "xxx", "s", "S", "k", "K", "@", ".", ".35", "35", "1", "27", "192.168.1.35", " ", " ", "\n", "=", "&", "/", "a.b@c.x", "zz", "ababab", "x@", "a@b@", "9.9.9.", "~", "x~", "~b", "@@@", "S~s~", "\x00", "\x1f", "\r\n", "\t", "_", "qqqq", "Q", "QRS", "abcdefghijklmnopqrstuvwxyz0123456789"]
FOREIGN = ["\u017f", "\u212a", "\u0663", "\u00e4", "\u20ac", "\U0001f600", "\u0085", "\u2028", "\u00a0"]

def text(d: Dice, n: int, foreign: bool) -> str:
    out: list[str] = []
    few = d.next(3) == 0
    a, b = d.next(len(WORDS)), d.next(len(WORDS))
    for _ in range(n):
        if foreign and d.next(9) == 0: out.append(FOREIGN[d.next(len(FOREIGN))])
        elif few: out.append(WORDS[a] if d.next(3) else WORDS[b])
        else: out.append(WORDS[d.next(len(WORDS))])
    return "".join(out)

def spans(r: re.Pattern, s: str, a: int, b: int) -> str:
    n, h = 0, 0
    first = ""
    for m in r.finditer(s, a, b):
        if n < 2: first += f"{m.start()}-{m.end()},"
        n += 1
        h = (h * 31 + m.start() * 7 + m.end()) % 1000003
        if n == 40: break
    return f"{n}:{h}:{first}"

def look(r: re.Pattern, s: str, d: Dice) -> str:
    n = len(s)
    a, b = d.next(n + 2), d.next(n + 4)
    m = r.search(s, a, b)
    k = r.match(s, a)
    f = r.fullmatch(s, a, b)
    t = r.search(s)
    at = 0
    steps = 0
    h = 0
    while at <= n and steps < 12:
        q = r.search(s, at)
        if q is None: break
        h = (h * 33 + q.start() * 5 + q.end()) % 1000003
        at = max(q.end(), at + 1)
        steps += 1
    return f"{spans(r, s, 0, n)} {spans(r, s, a, b)} {m.span() if m else (-1, -1)} {k.end() if k else -1} {f.end() if f else -1} {t.span() if t else (-1, -1)} {h} {ascii(r.sub('<>', s))[-30:]} {len(r.split(s))} {r.subn('', s, 2)[1]}"

d = Dice(1)
FLAGS = ["", "", "", "(?i)", "(?m)", "(?s)", "(?a)", "(?im)", "(?is)", "(?ia)"]
for k in range(500):
    p = FLAGS[d.next(len(FLAGS))] + "".join([PIECES[d.next(len(PIECES))] for _ in range(1 + d.next(6))])
    if d.next(5) == 0: p += "|" + PIECES[d.next(len(PIECES))] + PIECES[d.next(len(PIECES))]
    out: list[str] = []
    try:
        r = re.compile(p)
        for i in range(4): out.append(look(r, text(d, d.next(40) if i else 60 + d.next(60), i == 3), d))
    except re.error: out.append("error")
    print(k, ascii(p), "; ".join(out))

for k in (0, 1, 31, 32, 33, 34, 35, 36, 47, 48, 49, 50, 51, 52, 63, 64, 65, 66, 67, 68, 69, 99):
    for tail in ("~", "~x", "x~y", "35", "12.3", "a@b", "SK", "\n", "~\n"):
        s = "." * k + tail
        for p in ("~", "\\w*~\\w", "[0-9]+\\.[0-9]", "3(?=5)", "\\w@\\w$", "(?i)sk\\Z", "\\w~$", "~$", "~\\Z", "(?i)(?:s|k)k$"):
            m = re.search(p, s)
            q = re.search(p, s + s)
            print(m.span() if m else 0, q.span() if q else 0, end=" ")
        print()
