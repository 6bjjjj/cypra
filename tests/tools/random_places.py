"""random_places.py CYPRA FIRST END [-v] [-j N] [--native]     changes values that lie inside of others, by every way through fields, elements, dictionaries, properties and methods

The rule: `path = v` and `path op= v` change the same thing as in Python, or the program is refused; a change that nobody sees does not exist. Each seed makes 40 statements with paths of 1 to 5 steps in
functions, methods, loops, closures and at the top. CPython runs the same text with `struct` written as a dataclass. A statement that Cypra refuses is taken out and counted, with its reason.
Exit code 1 when a program prints something else."""
import collections, os, random, re, subprocess, sys, tempfile

HEAD = '''struct S:
    x: int
    y: int
    def __getitem__(self, i: int) -> int: return self.x if i == 0 else self.y
    def __setitem__(self, i: int, v: int):
        if i == 0: self.x = v
        else: self.y = v
    def grow(self, n: int): self.x += n
struct M:
    a: S
    b: S
    def __getitem__(self, i: int) -> S: return self.a if i == 0 else self.b
    def __setitem__(self, i: int, v: S):
        if i == 0: self.a = v
        else: self.b = v
    def swap(self): self.a.x, self.b.x = self.b.x, self.a.x
struct Wrap:
    m: M
    s: S
    @property
    def inner(self) -> S: return self.m.b
    @inner.setter
    def inner(self, v: S): self.m.b = v
class C:
    def __init__(self, n: int):
        self.s = S(n, n + 1)
        self.m = M(S(n + 2, n + 3), S(n + 4, n + 5))
        self.w = Wrap(M(S(n, 1), S(n, 2)), S(n, 3))
        self.xs = [S(n + i, i) for i in range(3)]
        self.ms = [M(S(i, n), S(n, i)) for i in range(2)]
        self.d = {"k": S(n, 7), "q": S(8, n)}
        self.dm = {1: M(S(n, 9), S(9, n))}
        self.hidden = S(n, -1)
        self.maybe = None
        if n >= 0: self.maybe = S(n, 5)
        self.pair = (S(n, 6), n)
        self.reads = 0
        self.log = 0
        self.row = [(S(n, 8), 1), (S(8, n), 2)]
        self.opts = [S(n, 4)]
    @property
    def p(self) -> S:
        self.note(5)
        return self.hidden
    @p.setter
    def p(self, v: S):
        self.note(6)
        self.hidden = v
    @property
    def only(self) -> S: return self.hidden
    def get(self) -> S: return self.hidden
    def pick(self, i: int) -> S:
        """by hand"""
        for k in range(3):
            if k == i: return self.xs[k]
        if i > 5: return self.hidden
        else: return self.m[1] if i % 2 else self.m.a
    def deep(self) -> S: return self.pick(1)
    def both(self) -> tuple[S, int]: return self.row[1]
    def big(self) -> M:
        self.note(7)
        return self.w.m
    def note(self, i: int): self.log = (self.log * 10 + i) % 1000000007
    def at(self, i: int) -> int:
        self.reads += 1
        self.note(i + 1)
        return i
    def text(self) -> str: return f"{self.s} {self.m} {self.w} {self.xs} {self.ms} {self.d} {self.dm} {self.hidden} {self.maybe} {self.pair} {self.row} {self.opts} {self.reads} {self.log}"
class Box:
    def __init__(self, n: int):
        self.c = C(n)
        self.cs = [C(n + 1), C(n + 2)]
    def text(self) -> str: return self.c.text() + "|" + "|".join([c.text() for c in self.cs])
'''
# type -> steps: (text, type of the result); "I" stands for an index
STEPS = {
    "Box": [(".c", "C"), (".cs[I]", "C")],
    "C": [(".s", "S"), (".m", "M"), (".w", "Wrap"), (".xs[J]", "S"), (".ms[I]", "M"), ('.d["k"]', "S"), ('.d["q"]', "S"), (".dm[1]", "M"), (".p", "S"), (".only", "S"), (".get()", "S"), (".hidden", "S"), (".maybe", "S"), (".pair[0]", "S"), (".row[I][0]", "S"), (".pick(K)", "S"), (".deep()", "S"), (".both()[0]", "S"), (".big()", "M"), (".opts[-1]", "S")],
    "Wrap": [(".m", "M"), (".s", "S"), (".inner", "S")],
    "M": [(".a", "S"), (".b", "S"), ("[I]", "S")],
    "S": [(".x", "int"), (".y", "int"), ("[I]", "int")],
}

def path(r, kind, me):
    text, want = "", r.choice(["int", "int", "int", "S", "M"])
    for _ in range(7):
        ways = [w for w in STEPS.get(kind, []) if w[1] != "int" or want == "int"]
        if not ways: break
        t, kind = r.choice(ways)
        for _ in range(t.count("I") + t.count("J") + t.count("K")):
            m = re.search("[IJK]", t); most = {"I": 1, "J": 2, "K": 6}[m[0]]; i = r.randint(0, most); how = r.random()
            t = t[:m.start()] + (str(i) if how < 0.6 else f"{me}.at({i})" if how < 0.8 else f"n % {most + 1}") + t[m.end():]
        text += t
        if kind == want: break
    return text, kind

def statement(r, me, root):
    at = "b.c" if root == "Box" else me; t, kind = path(r, root, at)
    if kind == "int": return r.choice([f"{me}{t} = {r.randint(-99, 99)}", f"{me}{t} = {at}.at(n % 9)", f"{me}{t} += {at}.at({r.randint(0, 8)})", f"{me}{t} -= {at}.xs[n % 3].x * 2", f"k = {me}{t} = n + 1", f"{me}{t}, k = {at}.at(3), 4", f"for {me}{t} in range(3): pass", f"{me}{t} += {r.randint(1, 9)}", f"{me}{t} -= n", f"{me}{t} *= -1", f"{me}{t} = {me}{t} + n"])
    if kind in ("S", "M") and re.search(r"(\)|(pair|both\(\)|row\[[^.]*\])\[0\]|only)$", t): return r.choice([f"{me}{t}.swap()" if kind == "M" else f"{me}{t}.grow({at}.at({r.randint(1, 5)}))", f"print({me}{t})"])  # not a place in Python, either
    if kind == "S": return r.choice([f"{me}{t} = S(n, {r.randint(0, 9)})", f"{me}{t}.grow({at}.at({r.randint(1, 5)}))", f"{me}{t}.x, {me}{t}.y = {r.randint(0, 9)}, n", f"{me}{t}[0], {me}{t}[1] = n, 4", f"{me}{t}.grow({r.randint(1, 5)})"])
    if kind == "M": return r.choice([f"{me}{t} = M(S(n, 1), S(2, n))", f"{me}{t}.swap()", f"{me}{t}[{at}.at(1)] = S(n, n)"])
    return "pass"

def make(seed):
    r = random.Random(seed); out, k = [HEAD], 0; calls = []
    for k in range(40):
        s = statement(r, "b", "Box"); form = r.randrange(6)
        if form == 0: body = f"def f{k}(b: Box, n: int):\n    {s}\n"
        elif form == 1: body = f"def f{k}(b: Box, n: int):\n    for n in range(n, n + 3):\n        {s}\n"
        elif form == 2: body = f"def f{k}(b: Box, n: int):\n    def inner():\n        {s}\n    inner()\n"
        elif form == 3: body = f"def f{k}(b: Box, n: int):\n    while n < 9:\n        n += 4\n        if n % 2 == 0:\n            {s}\n        else:\n            {s}\n"
        elif form == 4: body = f"def f{k}(b: Box, n: int):\n    try:\n        {s}\n    finally: n = 0\n"
        else:
            q = statement(r, "self", "C"); body = f"class D{k}(C):\n    def do(self, n: int):\n        {q}\ndef f{k}(b: Box, n: int):\n    c = D{k}(n)\n    c.do(n)\n    print(c.text())\n"
        out.append(f"#<{k}>\n{body}#</{k}>\n"); calls.append(k)
    out.append("def main():\n" + "".join(f"    b{k} = Box({r.randint(0, 9)})\n    f{k}(b{k}, {r.randint(0, 5)})\n    print({k}, b{k}.text())\n" for k in calls) + "main()\n")
    return "".join(out)

def without(text, k):
    text = re.sub(rf"#<{k}>\n.*?#</{k}>\n", f"#<{k}>\ndef f{k}(b: Box, n: int): pass\n#</{k}>\n", text, flags=re.S)
    return text

def one(cypra, seed, d, native):
    text = make(seed); f = os.path.join(d, f"p{seed}.cyp"); refused, said = [], []
    while len(refused) <= 40:                                       # what is refused is taken out, statement by statement
        open(f, "w", encoding="utf-8", newline="\n").write(text)
        p = subprocess.run([cypra, "check", f], capture_output=True, text=True, encoding="utf-8", errors="replace"); m = re.search(r"\.cyp:(\d+):\d+: error: (.*)", p.stderr)
        if not m: break
        line = int(m[1]); at = [int(x) for x in re.findall(r"#<(\d+)>", "\n".join(text.splitlines()[:line]))]
        if not at: break
        refused.append(re.sub(r"\b[A-Z]\w*\b", "T", m[2])[:110]); said.append(f"   refused: {text.splitlines()[line - 1].strip()} | {m[2][:120]}"); text = without(text, at[-1])
    p = subprocess.run([cypra, "run", *(["--native"] if native else ["--fast"] if seed % 3 else []), f], capture_output=True, text=True, encoding="utf-8", errors="replace")
    py = "from __future__ import annotations\nfrom dataclasses import dataclass\n" + re.sub(r"(?m)^struct (\w+):", r"@dataclass\nclass \1:", text)
    q = subprocess.run([sys.executable, "-I", "-c", py], capture_output=True, text=True, encoding="utf-8", errors="replace"); x, y = p.stdout.splitlines(), q.stdout.splitlines()
    if q.returncode: return seed, refused, said, f"seed {seed}: CPython stops: {q.stderr.splitlines()[-1]}", False
    if x == y and not p.returncode: os.unlink(f); return seed, refused, said, "", False
    out = []
    for n in range(40):                                             # every function that prints something else, not only the first
        mark = lambda v: [v[i - 1] + v[i] if re.search(rf"#<{n}>\nclass", text) else v[i] for i, l in enumerate(v) if l.startswith(f"{n} ")]
        u, v = mark(x), mark(y)
        if u == v or not v: continue
        u = u[0] if u else "(nothing) " + p.stderr[-300:]; v = v[0]; k = next((i for i, (a, b) in enumerate(zip(u, v)) if a != b), min(len(u), len(v))); body = re.search(rf"#<{n}>\n(.*?)#</{n}>", text, re.S)
        out.append(f"seed {seed}, function {n}: DIFFERENT\n{body[1] if body else ''}   Cypra   ...{u[max(0, k - 30):k + 50]}\n   Python ...{v[max(0, k - 30):k + 50]}")
    return seed, refused, said, "\n".join(out) or f"seed {seed}: DIFFERENT, exit {p.returncode} {p.stderr[-300:]}", True

def main():
    from concurrent.futures import ThreadPoolExecutor
    a = sys.argv[1:]; jobs = int(a.pop(a.index("-j") + 1)) if "-j" in a else 2; a = [x for x in a if x not in ("-v", "-j", "--native")]; cypra, first, end = os.path.abspath(a[0]), int(a[1]), int(a[2]); wrong, ran, refused = 0, 0, collections.Counter()
    with tempfile.TemporaryDirectory() as d, ThreadPoolExecutor(jobs) as ex:
        for seed, no, said, text, bad in ex.map(lambda s: one(cypra, s, d, "--native" in sys.argv), range(first, end)):
            ran += 40 - len(no); refused.update(no); wrong += bad
            if "-v" in sys.argv: print("\n".join(said))
            if text: print(text, flush=True)
    print(f"{end - first} programs, {ran} statements compared, {sum(refused.values())} refused, {wrong} programs different"); [print(f"   {n} x {t}") for t, n in refused.most_common(12)]
    sys.exit(wrong > 0)

if __name__ == "__main__": main()
