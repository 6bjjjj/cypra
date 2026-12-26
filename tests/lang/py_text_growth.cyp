# Long texts that grow where they lie while older values, slices and other texts still show their first bytes; slices that are only added or stripped

def grow(n: int) -> (str, list[str], list[int]):
    text = ""
    kept: list[str] = []
    sizes: list[int] = []
    other = "x"
    for i in range(n):
        text += f"<row {i}> some words in it </row {i}>\n"
        if i % 2000 == 0:
            kept.append(text)
            sizes.append(len(text))
            other += text[-40:]             # a second text that grows between
    text += other
    return text, kept, sizes

text, kept, sizes = grow(20000)
print(len(text), sizes, all(text.startswith(k) for k in kept), text[-60:])
# two values that go on from the same place
a = kept[3]
b = a
a += "first" * 9000
b += "second" * 9000
print(len(a), len(b), a[-10:], b[-10:], a[:sizes[3]] == b[:sizes[3]], kept[3] == text[:sizes[3]])
# a text that gets parts of itself
s = "abcdefghijklmnopqrstuvwxyz"
for i in range(15): s += s[i:]
print(len(s), hash(s) == hash(s[:]), s[1000:1050], s.count("xyz"))
u = "é" + "abc ü " * 5
for i in range(12): u += u[3:len(u) - i]
print(len(u), u[:20], u[-20:], u.count("ü"), len(u.encode()))

# an empty text takes the slice itself
def part(t: str, i: int, j: int) -> str:
    r = ""
    r += t[i:j]
    return r
def ends(t: str, i: int, j: int) -> (str, str, str): return t[i:j].strip(), t[i:j].lstrip(), t[i:j].rstrip()
line = "   {  a name that is longer than sixteen bytes   }  \t\n" * 50 + "\u3000 ideographic \u3000"
for i, j in [(0, 5), (4, 48), (5, 51), (0, 3), (3, 3), (9, 2), (-20, -1), (0, 100000), (60, 2000), (2700, 2760)]:
    for t in [line, line[:2700], "  short  "]: print(repr(part(t, i, j)), [repr(x) for x in ends(t, i, j)] if j - i < 200 else [len(x) for x in ends(t, i, j)])
names = {f"NAME_WITH_A_LONG_END_{i}": i for i in range(300)}
page = "".join([f"<td>{{{{  NAME_WITH_A_LONG_END_{i}  }}}}</td>" for i in range(400)])
found, at, out = 0, 0, ""
while True:
    i = page.find("{{", at)
    if i < 0: break
    j = page.find("}}", i)
    out += page[at:i]
    out += str(names.get(page[i + 2:j].strip(), -1))
    at = j + 2
out += page[at:]
print(len(out), out[:60], out[-60:])

import re
long = "é" + page * 20
print(len(re.sub(r"\{\{(.*?)\}\}", lambda m: str(names.get(m.group(1).strip(), -1)), page * 20)))
r = re.sub(r"\{\{(.*?)\}\}", lambda m: m.group(1).strip().lower(), long)
print(len(r), r[:80], r[-80:])
print(re.subn(r"(\d)(\d)", r"\2\1", "é 12 34 5 67 ü", 2), re.subn("x", lambda m: "", "abc"), re.sub("b*", "-", "abcé"), re.sub("a", lambda m: "", "aaa"))
