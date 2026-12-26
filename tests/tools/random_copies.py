"""random_copies.py CYPRA FIRST END [-j N] [-k DIR]     copy.copy, copy.deepcopy, .copy() and slices of lists and dicts whose parts have several types, next to CPython
Random values, one part of which may stand in several places; the copy is taken, then original and copy are changed in random places, and both are shown, with who is the same object as whom."""
import concurrent.futures as cf, os, random, subprocess, sys, tempfile

class Program:
    def __init__(self, seed): self.r = random.Random(seed); self.n = 0; self.out = ["import copy"]
    def leaf(self): return self.r.choice(["0", "1", "-7", "2.5", "'a'", "'text'", "''", "None", "True", "False", "b'by'", "10**12"])
    def value(self, depth, shared):
        """(source, shape): shape is a list or dict of shapes, or None for a leaf"""
        r = self.r
        if shared and r.random() < .2: return r.choice(shared)
        if depth == 0 or r.random() < .35: return self.leaf(), None
        kids = [self.value(depth - 1, shared) for _ in range(r.randint(1, 4))]
        if r.random() < .5: return "[" + ", ".join(k[0] for k in kids) + "]", [k[1] for k in kids]
        names = r.sample(["a", "b", "c", "d", "e"], len(kids))
        return "{" + ", ".join(f"'{n}': {k[0]}" for n, k in zip(names, kids)) + "}", dict(zip(names, (k[1] for k in kids)))
    def mixed(self, depth, shared):
        """a list or dict that surely has parts of several types, or the literal would be an ordinary list"""
        while True:
            s, k = self.value(depth, shared)
            if s[0] not in "[{" or s in "[]{}": continue
            if isinstance(k, dict): return s[:-1] + ", 'x': 1, 'y': 'z'}", {**k, "x": None, "y": None}
            if isinstance(k, list): return s[:-1] + ", 1, 'z']", k + [None, None]
    def path(self, shape):
        """a container inside of the shape, as an index expression"""
        p = ""
        while True:
            inner = [(i, s) for i, s in (enumerate(shape) if isinstance(shape, list) else shape.items()) if s is not None]
            if not inner or self.r.random() < .4: return p, shape
            i, shape = self.r.choice(inner); p += f"[{i!r}]"
    def change(self, name, shape):
        r = self.r; p, s = self.path(shape); x = r.choice([self.leaf(), "[1, 'n']", "{'k': 0, 'l': 'm'}"])
        if isinstance(s, list): return r.choice([f"{name}{p}.append({x})", f"{name}{p}[{r.randrange(len(s))}] = {x}", f"{name}{p}.insert(0, {x})", f"{name}{p}.clear()", f"{name}{p}.reverse()", f"{name}{p} += [{x}, 'w', 2]" if p else f"{name}.extend([{x}, 'w', 2])"])
        return r.choice([f"{name}{p}['new'] = {x}", f"{name}{p}[{r.choice(list(s))!r}] = {x}", f"{name}{p}.update({{'u': {x}, 'v': 'w', 't': 1}})", f"{name}{p}.pop({r.choice(list(s))!r})", f"{name}{p}.setdefault('s', {x})", f"{name}{p}.clear()"])
    def case(self):
        r = self.r; self.n += 1; i = self.n; o = self.out; shared = []
        o.append(f"def f{i}():")
        for k in range(r.randint(0, 2)):
            s, shape = self.mixed(1, []); o.append(f"    s{k} = {s}"); shared.append((f"s{k}", shape))
        s, shape = self.mixed(r.randint(1, 3), shared); o.append(f"    v = {s}")
        how = r.choice(["copy.copy(v)", "copy.deepcopy(v)", "copy.deepcopy(v)", "v.copy()"] + (["v[:]", "list(v)"] if isinstance(shape, list) else ["dict(v)"])); o.append(f"    w = {how}")
        plain = how.startswith(("list(", "dict("))          # an ordinary list or dict of mixed values: `is` between two types is refused
        o.append("    print(v == w)" if plain else "    print(v == w, v is w)")
        paths = {self.path(shape)[0] for _ in range(4)} - {""}
        o += [f"    print(v{p} is w{p}, v{p} == w{p})" for p in sorted(paths)]
        for _ in range(r.randint(1, 3)):
            name = r.choice("vw"); o += ["    try:", "        " + self.change(name, shape), "    except (KeyError, IndexError, TypeError, AttributeError) as e: print(type(e).__name__)"]
        o += ["    print(v)", "    print(w)"] + [f"    print({n})" for n, _ in shared] + [f"f{i}()"]
    def text(self):
        for _ in range(12): self.case()
        return "\n".join(self.out) + "\n"

def run(cmd, env=None):
    try: r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300, env=env)
    except subprocess.TimeoutExpired: return ["timeout"]
    return r.stdout.replace("\r", "").split("\n") + ([f"exit {r.returncode}", r.stderr[-600:]] if r.returncode else [])
def one(seed, cypra, d, keep):
    text = Program(seed).text(); p = os.path.join(d, f"c{seed}.cyp"); open(p, "w", encoding="utf-8", newline="\n").write(text)
    want, got = run([sys.executable, p]), run([cypra, "run", p], dict(os.environ, NO_COLOR="1"))
    if want == got: return None
    if keep: os.makedirs(keep, exist_ok=True); open(os.path.join(keep, f"copies{seed}.cyp"), "w", encoding="utf-8", newline="\n").write(text)
    i = next((i for i in range(max(len(want), len(got))) if want[i:i + 1] != got[i:i + 1]), 0)
    return f"{seed}: DIFFERENT in line {i + 1}\n  Python {' | '.join(want[i:i + 3])[:600]}\n  Cypra   {' | '.join(got[i:i + 3])[:900]}"
def main():
    a = sys.argv[1:]
    def option(n, d):
        if n not in a: return d
        i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep = int(option("-j", 2)), option("-k", None)
    if len(a) != 3: sys.exit(__doc__)
    bad = 0; seeds = range(int(a[1]), int(a[2]))
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(jobs) as pool:
        for x in pool.map(lambda s: one(s, a[0], d, keep), seeds):
            if x: bad += 1; print(x, flush=True)
    print(f"{len(seeds)} programs, {bad} different"); sys.exit(bad > 0)
if __name__ == "__main__": main()
