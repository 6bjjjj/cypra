"""random_scans.py FIRST COUNT -b CYPRA -d STD [-j N] [-k]     loops that walk over the characters of a text, lookups in sets of texts, loops over s.split(): against CPython
What the compiler makes of them (cgen/skip.rs, tight.rs text_table, cy_split_more) looks at 16 or 64 bytes at once and must not show: every class of characters, runs of every length, the end of the
text, characters that are not ASCII, an index that starts behind the end or below 0, the index as a variable, a field or an element of a list, what the variables hold behind the loop, exceptions."""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

CHARS = "abcxyzABCXYZ0189_ ,;:.\"'\\/<>&#=+-*(){}[]\t\n\r~!"
class G:
    def __init__(self, seed): self.r = random.Random(seed); self.top = []
    def test(self, c, depth=0): # an expression about the character c
        r = self.r; k = r.randrange(13 if depth < 2 else 9); q = repr(r.choice(CHARS)); w = repr("".join(r.sample(CHARS, r.randint(2, 8))))
        if k < 2: return f"{c} == {q}"
        if k < 4: return f"{c} != {q}"
        if k == 4: return f"{c} in {w}"
        if k == 5: return f"{c} not in {w}"
        if k == 6: return f"{c}.{r.choice(['isdigit', 'isalpha', 'isalnum', 'isspace', 'isupper', 'islower'])}()"
        if k == 7: return f"{c} {r.choice(['<', '<=', '>', '>='])} {q}"
        if k == 8: return r.choice([f"ord({c}) {r.choice(['<', '>=', '==', '!='])} {r.choice([32, 48, 57, 97, 126, 127, 128])}", f"{c} in SMALL", f"{c} not in SMALL"])
        a, b = self.test(c, depth + 1), self.test(c, depth + 1)
        return f"({a} {r.choice(['and', 'or'])} {b})" if k < 12 else f"not ({a})"
    def function(self, n):
        r = self.r; kind = r.choice(["while", "while", "field", "true", "true", "for", "enumerate", "element", "bound"]); c = "s[i]"; out = [f"def f{n}(s: str, i: int) -> str:"]
        if kind == "while": out += [f"    n = len(s)", f"    while i < {r.choice(['n', 'len(s)'])} and {self.test(c)}: i += 1", "    return f'{i}'"]
        elif kind == "bound": out += [f"    m = {r.randint(0, 90)}", f"    while i < m and i < len(s) and {self.test(c)}: i += 1", "    return f'{i} {m}'"]
        elif kind == "field": out += [f"    b = At(s, i)", f"    while b.i < len(b.s) and {self.test('b.s[b.i]')}: b.i += 1", "    return f'{b.i}'"]
        elif kind == "element": out += [f"    b = [i, 0]", f"    while b[0] < len(s) and {self.test('s[b[0]]')}: b[0] += 1", "    return f'{b}'"]
        elif kind == "true":
            t = r.choice(["while True:", "while i < len(s):"]); hits = r.random() < .5
            out += ["    c, hits, rounds = '?', 0, 0", "    try:", f"        {t}", "            c = s[i]", f"            if {self.test('c')}:", f"                {r.choice(['break', 'hits += 1; i += 2', 'hits += i; i += 1'])}",
                    f"            elif {self.test('c')}:", f"                {r.choice(['i += 3', 'hits += ord(c); i += 1', 'i += 1'])}", "            else: i += 1", "    except IndexError as e: hits += 1000", "    return f'{i} {c!r} {hits}'"]
        elif kind == "for": out += ["    c, k = '?', 0", "    for c in s:", f"        if {self.test('c')}: {r.choice(['k += 1', 'k += ord(c)', 'break', 'return c'])}", "    return f'{c!r} {k}'"]
        else: out += ["    j, c, k = -1, '?', 0", f"    for j, c in enumerate(s{r.choice(['', ', 7'])}):", f"        if {self.test('c')}: {r.choice(['k += j', 'break', 'k = j * 2'])}", "    return f'{j} {c!r} {k}'"]
        self.top += out
    def text(self):
        r = self.r; k = r.randrange(8); n = r.choice([0, 1, 5, 14, 15, 16, 17, 31, 33, 64, 65, 100, 200]); few = "".join(r.sample(CHARS, 3))
        if k == 0: return r.choice(CHARS) * n
        if k < 4: return "".join(r.choice(few) if r.random() < .05 else r.choice("abcxyz0189_") for _ in range(n))
        if k < 6: return "".join(r.choice(CHARS) for _ in range(n))
        if k == 6: return "".join(r.choice(few + "ab  ") for _ in range(n))
        return "".join(r.choice(CHARS) if r.random() < .9 else r.choice("éñ日\u2003ß١") for _ in range(n))
    def program(self):
        r = self.r; words = sorted({self.text()[:r.choice([1, 2, 3, 8, 15, 17, 40])] for _ in range(r.choice([3, 6, 20, 60]))}); small = sorted(set(r.sample(CHARS, r.choice([2, 5, 9]))))
        self.top = ["class At:", "    def __init__(self, s: str, i: int) -> None:", "        self.s = s", "        self.i = i", f"WORDS = {{{', '.join(map(repr, words))}}}", f"SMALL = {r.choice(['{%s}', '[%s]', '(%s,)']) % ', '.join(map(repr, small))}"]
        for n in range(8): self.function(n)
        texts = [self.text() for _ in range(10)] + r.sample(words, min(3, len(words)))
        self.top += [f"TEXTS = [{', '.join(map(repr, texts))}]", "for t in TEXTS:", f"    for i in (0, {r.randint(1, 20)}, -{r.randint(1, 9)}, len(t), len(t) + 2):", "        r = []"]
        for n in range(8): self.top += ["        try: r.append(f%d(t, i))" % n, "        except IndexError as e: r.append(str(e))"]
        sep = r.choice(CHARS)
        self.top += ["        print(i, r)", "    k, total = 0, 0", "    for w in t.split():", "        k += 1", "        if w in WORDS: total += len(w)", f"    print(k, total, t in WORDS, [w for w in t.split({sep!r})] == t.split({sep!r}), [w for w in t.split()] == t.split())",
                     f"    for w in t.split({sep!r}):", f"        if len(w) > {r.randint(0, 12)}: break", "        k += 1", "    print(k, repr(w))"]
        return "\n".join(self.top) + "\n"
def main():
    a = sys.argv[1:]
    def opt(n, d=None):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
        return d
    b, std, jobs = os.path.abspath(opt("-b")), opt("-d"), int(opt("-j", "3")); keep = "-k" in a; first, count = int(a[0]), int(a[1]); env = {**os.environ, "NO_COLOR": "1", "PYTHONIOENCODING": "utf-8"}
    if std: env["CYPRA_STD"] = os.path.abspath(std)
    d = tempfile.mkdtemp(dir="."); bad = {"differ": 0, "refused": 0}
    def run(seed):
        f = os.path.join(d, f"s{seed}.cyp"); open(f, "w", encoding="utf-8", newline="\n").write(G(seed).program())
        p, q = (subprocess.run(c, capture_output=True, text=True, encoding="utf-8", env=env) for c in ([sys.executable, f], [b, "run", f])); return seed, p, q, f
    with ThreadPoolExecutor(jobs) as ex:
        for seed, p, q, f in ex.map(run, range(first, first + count)):
            if p.returncode: print(seed, "GENERATOR:", p.stderr.strip().split("\n")[-1]); continue
            if p.stdout == q.stdout:
                if not keep: os.unlink(f)
                continue
            err = ": error: " in q.stdout + q.stderr and "@program" not in q.stdout + q.stderr; bad["refused" if err else "differ"] += 1; x, y = p.stdout.split("\n"), q.stdout.split("\n"); k = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)) - 1)
            print(seed, "REFUSED " + next(l for l in (q.stdout + q.stderr).split("\n") if ": error: " in l)[-200:] if err else f"DIFFERS line {k + 1}\n   want {x[k][:220]}\n   got  {y[k][:220]} {q.stderr[-200:]}")
    print(count, "programs:", bad); sys.exit(1 if bad["differ"] else 0)
if __name__ == "__main__": main()
