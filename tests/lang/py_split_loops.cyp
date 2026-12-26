# Loops over s.split() and s.split("x"): every length around the blocks of 64 bytes, short and long words, break, continue, changes on the way
def words(s: str) -> list[str]:
    out = []
    for w in s.split(): out.append(w)
    return out
def parts(s: str) -> list[str]:
    out = []
    for w in s.split(","): out.append(w)
    return out
bad = 0
for n in range(0, 300):
    s = " ".join(["w" * (k % 19) for k in range(n)])
    if words(s) != s.split(): bad += 1
    t = s.replace(" ", ",")
    if parts(t) != t.split(","): bad += 1
    if words("x" * n) != ("x" * n).split(): bad += 1
    if parts("," * n) != ("," * n).split(","): bad += 1
    if words(" " * n + "end") != ["end"]: bad += 1
print(bad)
print(words(""), words("   "), words("one"), words(" a  b\tc\n"), parts(""), parts(","), parts("a,,b"), words("é à\u2003b\x1fc"), parts("é,à,日本"))
text = "the quick brown fox jumps over the lazy dog and a_word_of_more_than_fifteen_bytes " * 40
seen = {}
for w in text.split(): seen[w] = seen.get(w, 0) + 1
print(len(seen), seen["the"], seen["a_word_of_more_than_fifteen_bytes"])
count = 0
for i, w in enumerate(text.split()):
    if w == "lazy" and i > 100: break
    if w == "fox": continue
    count += 1
print(count, i, w)
for a in "1 2 3".split():
    for b in "x,y".split(","): print(a + b, end=" ")
print()
s = "a b c d"
for w in s.split(): s += w
print(s)
kept = []
for w in ("long words that have to live on after the loop " * 3 + "abcdefghijklmnopqrstuvwxyz").split(): kept.append(w)
garbage = [str(k) * 20 for k in range(1000)]
print(kept[-1], len(kept), sum(len(w) for w in text.split()), [int(x) for x in "1,2,3".split(",")], max(text.split(), key=len))
def gen(s: str):
    for w in s.split(): yield w.upper()
print(list(gen("x yy zzz")), dict(p.split("=") for p in "a=1;b=2".split(";")))
for w in "none".split("-"): print(w)
