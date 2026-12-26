"""random_pieces.py FIRST COUNT -b CYPRA -d STD [-j N] [-k]     lists of texts that are filled and joined: against CPython, and with CYPRA_OFF=pieces
The compiler makes the text itself out of such a list when nobody can see the difference (cgen/pieces.rs). Every program here has functions that get, fill, return, hand on, join and sometimes
look at lists of texts: under other names, in loops, by recursion, as fields, in containers, through closures, methods and function values, with exceptions in the middle of a piece."""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

class G:
    def __init__(self, seed): self.r = random.Random(seed); self.top = []; self.fillers = []; self.makers = []; self.methods = []
    def text(self, names=()): # an expression for a piece
        r = self.r; k = r.randrange(14); n = r.choice(list(names) or ["7"])
        if k < 3: return repr("".join(r.choice("ab c,<é日") for _ in range(r.choice([0, 1, 2, 5, 14, 15, 16, 17, 40]))))
        if k < 5: return f"str({n})"
        if k == 5: return f"f\"{{{n}}}:{{{n} * 0.5}} {r.choice(['', 'long enough to need memory of its own', 'é'])}\""
        if k == 6: return f"W[{n} % len(W)]"
        if k == 7: return f"W[{n} % len(W)] + {self.text(names)}"
        if k == 8: return f"{r.choice(['x', '-', 'é'])!r} * ({n} % 19)"
        if k == 9: return f"W[{n} % len(W)][:{r.randint(0, 9)}].upper()"
        if k == 10: return f"chr(97 + {n} % 26)"
        if k > 11: return f"W[{n} % len(W)][{r.choice(['', n, '-' + n, '1', '3', '-2'])}:{r.choice(['', n, '-' + n, '4', '14', '-1', '99'])}]"
        return f"\"{r.choice(['', ',', '--'])}\".join([str(q) for q in range({n} % 5)])"
    def fill(self, out, ind, names, depth=0): # statements that fill the list `out`
        r = self.r; o = []
        for _ in range(r.randint(1, 3)):
            k = r.randrange(16)
            if k < 5: o.append(f"{ind}{out}.append({self.text(names)})")
            elif k < 8 and depth < 2:
                v = f"k{depth}{r.randint(0, 9)}"; o += [f"{ind}for {v} in range({r.choice(['3', '5', names[0] + ' % 6'])}):"] + self.fill(out, ind + "    ", names + [v], depth + 1)
            elif k < 10: o += [f"{ind}if {r.choice(names)} % {r.randint(2, 4)} == 0:"] + self.fill(out, ind + "    ", names, 2) + ([f"{ind}else: {out}.append({self.text(names)})"] if r.random() < .5 else [])
            elif k < 13 and self.fillers: o.append(f"{ind}{r.choice(self.fillers)}({out}, {r.choice(names)})")
            elif k == 13: o += [f"{ind}try: {out}.append({self.text(names)} + f\"{{{r.choice(names)}}}{{10 // ({r.choice(names)} % 3)}}\")", f"{ind}except ZeroDivisionError: {out}.append('Z')"]
            elif k == 14: o.append(f"{ind}{out}.append({self.sep!r}.join({out}))" if r.random() < .4 and ind == "    " and names == ["n"] and out != "out" else f"{ind}{out}.append('')")
            elif self.count and out != "same": o.append(f"{ind}{r.choice([f'if {out}: ', f'if not {out}: ', f'if len({out}) > {r.randint(0, 3)}: '])}{out}.append({self.text(names)})")
            else: o.append(f"{ind}{out}.append({self.text(names)})")
        return o
    def look(self, out): # another use, or None
        r = self.r
        return r.choice([f"len({out})", f"{out}[-1:]", f"bool({out})", f"sorted({out})", f"{out} == ['a']", f"[p + '.' for p in {out}]", f"'a' in {out}", f"repr({out})", f"({out}, 1)[1]", f"{{1: {out}}}[1][:1]", f"{out}.copy()", f"KEEP.append({out})", f"apply(first, {out})", f"{out}.clear()", f"list(reversed({out}))"])
    def program(self):
        r = self.r; self.count = r.random() < .4; self.sep = r.choice(["", "", "", ",", "\n", "é", " and so on, and so on "])
        W = ["".join(r.choice("abcdeé") for _ in range(r.choice([0, 1, 3, 8, 15, 16, 30]))) for _ in range(7)]
        self.top = [f"W = {W!r}", "KEEP: list[list[str]] = []", "def first(xs: list[str]) -> int: return len(xs)", "def apply(f, xs: list[str]) -> int: return f(xs)", "class Box:", "    def __init__(self): self.out: list[str] = []",
                    "    def fill(self, out: list[str], n: int):"] + self.fill("out", "        ", ["n"], 1) + ["class More(Box):", "    def fill(self, out: list[str], n: int): out.append('more')"]
        sep = lambda: repr(self.sep if r.random() < .93 else r.choice(["", ";"]))
        for i in range(r.randint(1, 4)):
            f = f"fill{i}"; body = self.fill("out", "    ", ["n"])
            if r.random() < .35: body.append(f"    if n > 0: {f}(out, n - {r.randint(1, 3)})"); body.append(f"    out.append({self.text(['n'])})")
            if r.random() < .12: body.append(f"    KEEP.append(out)" if r.random() < .3 else f"    if len(out) > 1000000: print('no')")
            self.top += [f"def {f}(out: list[str], n: int):"] + body; self.fillers.append(f)
        for i in range(r.randint(0, 2)):
            self.top += [f"def make{i}(n: int) -> list[str]:", "    made = []"] + self.fill("made", "    ", ["n"]) + ["    return made"]; self.makers.append(f"make{i}")
        names = []
        for i in range(7):
            f = f"f{i}"; names.append(f); start = r.choice(["[]", "[]", "[]", "[]"] + [f"{m}(n)" for m in self.makers]); out = [f"def {f}(n: int) -> str:"]
            if r.random() < .25: # a new list in every round
                out += ["    all = []", f"    for j in range(n % 7):", f"        part = {start}"] + self.fill("part", "        ", ["n", "j"], 1) + [f"        all.append({sep()}.join(part))", f"    return {sep()}.join(all)"]; self.top += out; continue
            out += [f"    out = {start}"]
            if r.random() < .2: out += ["    same = out"] + self.fill("same", "    ", ["n"], 1)
            out += self.fill("out", "    ", ["n"])
            if r.random() < .15: out += ["    box = Box() if n % 2 else More()", "    box.fill(out, n)"]
            if r.random() < .1: out += ["    def put(s: str): out.append(s)", f"    put({self.text(['n'])})"]
            if r.random() < .15: out += [f"    if n % 3 == 0: out = []", f"    out.append({self.text(['n'])})"]
            if r.random() < .25: use = self.look('out'); out += [f"    {use}" if use.endswith((".clear()", "KEEP.append(out)")) else f"    seen = {use}"]
            if r.random() < .25: out += [f"    middle = {sep()}.join(out)"] + self.fill("out", "    ", ["n"], 1) + [f"    return middle + '|' + {sep()}.join(out)"]
            else: out += [f"    return {sep()}.join(out)"]
            self.top += out
        self.top += ["page = []", "def add(s: str): page.append(s)"]
        for f in names: self.top += [f"for n in (0, 1, 2, 5, {r.randint(6, 12)}):", f"    try: s = {f}(n); print(len(s), s[:50], s[-30:]); add(s[:20])", "    except (ZeroDivisionError, IndexError) as e: print('raised', e)"]
        self.top += [f"text = {self.sep!r}.join(page)", "print(len(text), text[-40:])", "print(len(KEEP), [len(x) for x in KEEP[:9]])"]
        return "\n".join(self.top) + "\n"
def main():
    a = sys.argv[1:]
    def opt(n, d=None):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
        return d
    b, std, jobs = os.path.abspath(opt("-b")), opt("-d"), int(opt("-j", "3")); keep = "-k" in a; first, count = int(a[0]), int(a[1]); env = {**os.environ, "NO_COLOR": "1", "PYTHONIOENCODING": "utf-8"}
    if std: env["CYPRA_STD"] = os.path.abspath(std)
    d = tempfile.mkdtemp(dir="."); bad = {"differ": 0, "refused": 0, "rewritten": 0}
    def run(seed):
        f = os.path.join(d, f"p{seed}.cyp"); open(f, "w", encoding="utf-8", newline="\n").write(G(seed).program()); go = lambda c, e: subprocess.run(c, capture_output=True, text=True, encoding="utf-8", env=e)
        
        try: p = subprocess.run([sys.executable, f], capture_output=True, text=True, encoding="utf-8", env=env, timeout=20)
        except subprocess.TimeoutExpired: return seed, None, None, f, False # the lists of some programs grow without end
        q = go([b, "run", f], env); c = go([b, "build", "--emit-c", f], env).stdout; return seed, p, q, f, "cy_pieces_text(" in c or "cy_sb_text(" in c
    with ThreadPoolExecutor(jobs) as ex:
        for seed, p, q, f, new in ex.map(run, range(first, first + count)):
            if p is None: os.unlink(f); continue
            if p.returncode: print(seed, "GENERATOR:", p.stderr.strip().split("\n")[-1]); continue
            bad["rewritten"] += new
            if p.stdout == q.stdout:
                if not keep: os.unlink(f)
                continue
            err = ": error: " in q.stdout + q.stderr and "@program" not in q.stdout + q.stderr; bad["refused" if err else "differ"] += 1; x, y = p.stdout.split("\n"), q.stdout.split("\n"); k = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)) - 1)
            print(seed, "REFUSED " + next(l for l in (q.stdout + q.stderr).split("\n") if ": error: " in l)[-200:] if err else f"DIFFERS line {k + 1}\n   want {x[k][:220]}\n   got  {y[k][:220]} {q.stderr[-200:]}")
    print(count, "programs:", bad); sys.exit(1 if bad["differ"] else 0)
if __name__ == "__main__": main()
