# Texts, joined lists and small functions in loops that run on all cores.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def name(n: int) -> str: return f"n{n}"
def long(n: int) -> str: return f"a text of more than fifteen bytes, number {n}, " + "xyz" * (n % 5)
def arabic(n: int) -> str: return "سلام " * (n % 4 + 1) + str(n)
def score(t: str) -> int:
    s = 0
    for c in t:
        if c.isdigit(): s += ord(c) - 48
        elif c in "aeiou": s += 10
    return s
def at(xs, w, x, y): return xs[y * w + x] * 2 + 1
def put(xs, i, v): xs[i] = v
class Word:
    text: str
    count: int
    def __init__(self, text: str, count: int):
        self.text = text
        self.count = count
    def longer(self, k: int) -> str: return self.text + "-" * (k % 20)
def main():
    n = 120
    print("".join(name(work(i)) for i in range(n)))
    print(", ".join(long(work(i) % 9) for i in range(20)))
    sep = " | "
    print(sep.join([arabic(work(i) % 11) for i in range(20)]))
    sep = " and then a separator that is long "
    print(sep.join([str(work(i)) for i in range(20) if work(i) % 2]))
    print("[" + ",".join("" if i % 3 else str(work(i)) for i in range(20)) + "]")
    print("\n".join("".join(chr(97 + (work(i * j) + j) % 26) for j in range(20)) for i in range(20)))
    words = [long(work(i)) if i % 2 else name(i) for i in range(n)]
    print(words[:4], sum(len(w) for w in words), sum(score(w) for w in words))
    upper = [w.upper()[3:40] for w in words]
    print(upper[:4], upper[-1])
    for i in range(n): words[i] = words[i][2:] + str(work(i))
    print(words[:4])
    seen: dict[str, int] = {}
    for w in words:
        k = w[-5:]
        seen[k] = seen.get(k, 0) + score(w)
    print(len(seen), sorted(seen.items())[:5])
    best = ""
    for i in range(n):
        t = arabic(work(i))
        if score(t) > score(best): best = t
    print(best)
    text = ""
    for i in range(n): text += long(work(i))[:7]
    print(len(text), text[:50])
    ws = [Word(name(i), work(i)) for i in range(n)]
    for w in ws: w.text = w.longer(w.count)
    print([w.text for w in ws][:5], ws[-1].text)
    for i in range(n):
        ws[i].count = score(ws[i].text) + work(i)
    print(sum(w.count for w in ws))
    w, h = 40, 30
    xs = [work(i) for i in range(w * h)]
    ys = [0] * (w * h)
    for y in range(h):
        for x in range(w): put(ys, y * w + x, at(xs, w, x, y) + at(xs, w, (x + 1) % w, y))
    print(ys[:9], sum(ys))
    lines = "\n".join(f"{i},{work(i)},{name(i)}" for i in range(n)).split("\n")
    rows = [line.split(",") for line in lines]
    print(rows[5], sum(int(r[1]) for r in rows))
    pairs = [(line[:3], len(line), line.split(",")[2]) for line in lines]
    print(pairs[7], max(p[1] for p in pairs))
    sets = [set(line) for line in lines]
    print([len(s) for s in sets][:10])
    try:
        for i in range(n): words[i] = str(int(words[i][-1:]) // (i - 77))
    except ZeroDivisionError: print("division", words[70:80])
main()
def term(v: int, k: int) -> str: return "" if v == 0 else f"{v} x" if k == 1 else f"{v} x**{k}"
def together():
    # texts that are put together in the ordered part, of values that other cores have worked out
    s = "0"
    for k, v in enumerate([work(i) % 9 - 4 for i in range(60)]):
        t = term(v, k)
        if k == 0: s = t
        elif t.startswith("-"): s += " - " + t[1:]
        elif t: s += " + " + t
    print(s)
    a, b = "", ""
    for i in range(60):
        t = long(work(i))
        a = a + t[2:6] + "." + t[-3:]
        b += f"<{t[i % 9:12]}>" if i % 2 else t[3:8] + "/" + str(work(i))
        if i % 7 == 0: print(t[1:] + "!" + t[:4], t[5:], f"{t[2:]}{work(i)}")
    print(a)
    print(b)
    parts: list[str] = []
    for i in range(60):
        t = arabic(work(i))
        if work(i) % 3: parts.append(t[2:] + "," + t[:1])
        else: parts += [t[1:], "=" + t[4:]]
    print("".join(parts), len(parts))
together()
