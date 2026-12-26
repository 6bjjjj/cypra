# Loops that only move an index over characters, in every form: short and long runs, the end of the text, characters that are not ASCII
def idents(s: str) -> list[str]:
    out, i, n = [], 0, len(s)
    while i < n:
        c = s[i]
        if c.isalpha() or c == "_":
            start = i
            i += 1
            while i < n and (s[i].isalnum() or s[i] == "_"): i += 1
            out.append(s[start:i])
        elif c.isdigit():
            start = i
            while i < n and s[i] in "0123456789abcdefABCDEF": i += 1
            out.append(s[start:i])
        else: i += 1
    return out
def fields(s: str) -> list[str]:
    out, i, n = [], 0, len(s)
    while i <= n:
        j = i
        while j < n and s[j] != "," and s[j] != "\n": j += 1
        out.append(s[i:j])
        i = j + 1
    return out
class Reader:
    def __init__(self, text: str) -> None:
        self.text = text
        self.pos = 0
    def space(self) -> int:
        while self.pos < len(self.text) and self.text[self.pos] in " \t\n\r": self.pos += 1
        return self.pos
    def string(self) -> str:
        self.pos += 1
        start, parts = self.pos, []
        while True:
            c = self.text[self.pos]
            if c == '"': break
            elif c == "\\":
                parts.append(self.text[start:self.pos])
                parts.append(self.text[self.pos + 1].upper())
                self.pos += 2
                start = self.pos
            else: self.pos += 1
        parts.append(self.text[start:self.pos])
        self.pos += 1
        return "".join(parts)
def last_seen(s: str, stop: str) -> tuple[str, int]:
    ch, i = "", 0
    while i < len(s):
        ch = s[i]
        if ch == ";": return ("semicolon", i)
        elif ch == stop: i += 100
        else: i += 1
    return (ch, i)
def no_bound(s: str) -> str:
    i = 0
    try:
        while s[i] != "!": i += 1
        return str(i)
    except IndexError as e: return f"{e} at {i}"
def ranges(s: str) -> list[int]:
    r = []
    for first in range(0, len(s), 7):
        i = first
        while i < len(s) and "a" <= s[i] <= "z": i += 1
        r.append(i)
        i = first
        while i < len(s) - 3 and not (s[i] == "x" or ord(s[i]) >= 121): i += 1
        r.append(i)
        i = first
        while i < 40 and i < len(s) and not s[i].isspace(): i += 1
        r.append(i)
    return r
long = "word_" * 9 + "42 " + "x1f, " + "a" * 15 + " " + "b" * 16 + " " + "c" * 17 + "," + "0123456789abcdef" * 3 + "g" + ",\n" + "é" + "tail"
for s in (long, "", "a", "short one", "éa_b1 naïve_word_that_is_long_enough x", " " * 40 + "end", "x" * 64, long[:-5], ",,\n,"):
    print(idents(s), [len(f) for f in fields(s)], fields(s)[-1], ranges(s))
    print(Reader(s).space(), last_seen(s, "g"), last_seen(s, "~"), last_seen(s + ";", "~"), no_bound(s), no_bound(s + "!"))
for q in ('"plain"', '"' + "text without an end of the usual kind " * 4 + '"', '"a\\nb\\"c' + "d" * 50 + '\\\\"', '""', '"é and more text behind it, long"'):
    r = Reader(q + "  \t rest")
    print(r.string(), r.pos, r.space())
try: Reader('"' + "never closed " * 5).string()
except IndexError as e: print(e)
i = 0
while i < len(long) and long[i] != "g": i += 1
print(i)
# for loops that do something for few characters only: also what the variables hold behind the loop
def escape(s: str) -> str:
    out, start = [], 0
    for i, c in enumerate(s):
        if c < " " or c > "~" or c == '"' or c == "\\":
            if start < i: out.append(s[start:i])
            out.append(f"\\u{ord(c):04x}")
            start = i + 1
    out.append(s[start:])
    return "".join(out)
def ends(s: str) -> tuple[int, str, int]:
    i, c, hits = -1, "?", 0
    for i, c in enumerate(s, 5):
        if c == "#": hits += i
    return (i, c, hits)
def first(s: str, w: str) -> int:
    k = 0
    for c in s:
        if c in "<>&": k += 1
        if c == w: return k
    return -k
def stop(s: str) -> str:
    for c in s:
        if c == "#" or c == "\n": break
    return c
for s in (long, "a#b", "x" * 63 + "#", "#" * 3, "plain text that goes on for more than a few blocks of sixteen" * 3, "tab\tand \"quotes\" and é" + "z" * 40, "q" * 16, "q" * 17 + "\n"):
    print(escape(s), ends(s), first(s + "<&!", "!"), repr(stop(s)))
print(ends(""), escape(""))
