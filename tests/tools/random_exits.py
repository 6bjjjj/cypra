"""random_exits.py CYPRA FIRST END [-j N] [-k DIR]     random programs that end in some way, next to CPython: output, error text and exit code
How it ends (sys.exit, raise SystemExit, exit, a class below SystemExit, an error, nothing), with what (nothing, None, numbers, bool, text, other values), where (at the top,
in functions, try, with, finally, except, a thread, atexit) and what is done with it on the way (caught, shown, raised again)."""
import concurrent.futures as cf, os, random, subprocess, sys, tempfile

VALUES = ["", "None", "0", "1", "5", "255", "256", "300", "-1", "True", "False", "'bad'", "''", "'two\\nlines'", "2.5", "(1, 2)", "[3]", "code()", "text()", "nothing()", "maybe(1)", "maybe(0)"]
HEAD = """import atexit, sys, threading
class Quit(SystemExit): pass
class Room:
    def __enter__(self): return self
    def __exit__(self, *a): print("leave")
def code(): return 7
def text(): return "word " * 2
def nothing(): print("nothing")
def maybe(x): return 4 if x else None
"""

class Program:
    def __init__(self, seed):
        self.r = random.Random(seed); self.n = 0; self.out = []; self.late = []
    def end(self):
        r = self.r; v = r.choice(VALUES); k = r.random()
        if k < .3: return f"sys.exit({v})"
        if k < .6: return f"raise SystemExit({v})" if v else "raise SystemExit"
        if k < .7: return f"exit({v})"
        if k < .8: return f"raise Quit({v})"
        if k < .9: return "raise ValueError('oops')"
        return "print('goes on')"
    def block(self, depth, ind):
        """the lines of a block that may end the program"""
        r = self.r; p = "    " * ind; k = r.random(); self.n += 1; i = self.n
        if depth == 0 or k < .2: return [p + f"print({i})", p + self.end()]
        if k < .35: return [p + "try:"] + self.block(depth - 1, ind + 1) + [p + f"finally: print('finally', {i})"]
        if k < .5: return [p + "with Room():"] + self.block(depth - 1, ind + 1)
        if k < .75:
            what = r.choice(["print(repr(e), e, e.code)", "print(e.code is None, e.code == 5, e.code == 'bad')", "sys.exit(e.code)", "raise", "raise SystemExit(e.code)", "print(type(e).__name__)"])
            return [p + "try:"] + self.block(depth - 1, ind + 1) + [p + r.choice(["except SystemExit as e:", "except Quit as e:"]), p + f"    print('caught', {i})", p + "    " + what] + (
                [p + f"finally: print('and', {i})"] if r.random() < .3 else [])
        if k < .85: return [p + "try:"] + self.block(depth - 1, ind + 1) + [p + "except Exception as e: print('error', e)"]
        f = f"f{i}"
        self.late += [f"def {f}():"] + self.block(depth - 1, 1)
        if k < .93: return [p + f"{f}()"]
        return [p + f"t{i} = threading.Thread(target=quiet, args=({f},))", p + f"t{i}.start()", p + f"t{i}.join()", p + f"print('joined', {i})"]
    def text(self):
        r = self.r; top = []
        for _ in range(r.choice([0, 0, 1, 2])):
            self.n += 1; top.append(r.choice([f"atexit.register(print, 'bye', {self.n})", f"atexit.register(lambda: print('late', {self.n}))"]))
        body = self.block(r.randint(0, 3), 0) + ["print('end')"]
        # an error in a thread is reported with a traceback, which is another matter
        quiet = ["def quiet(f):", "    try: f()", "    except ValueError as e: print('in thread', e)"]
        return HEAD + "\n".join(quiet + self.late + top + body) + "\n"

def last(err):
    """of a traceback only the last line: the message of the error"""
    lines = [l for l in err.replace("\r", "").splitlines() if "preparing the runtime" not in l and not l.startswith(("called from ", "hint: "))]
    for i, l in enumerate(lines):
        if l.startswith("Traceback") or ".cyp:" in l: return lines[:i] + lines[-1:]
    return lines
def run(cmd, env=None):
    try: r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300, env=env)
    except subprocess.TimeoutExpired: return "timeout", "", []
    return r.returncode, r.stdout.replace("\r", ""), last(r.stderr)

def one(seed, cypra, d, keep):
    text = Program(seed).text(); p = os.path.join(d, f"e{seed}.cyp")
    open(p, "w", encoding="utf-8", newline="\n").write(text)
    want, got = run([sys.executable, p]), run([cypra, "run", p], dict(os.environ, NO_COLOR="1"))
    if want == got: os.remove(p); return None
    if keep: os.makedirs(keep, exist_ok=True); open(os.path.join(keep, f"exits{seed}.cyp"), "w", encoding="utf-8", newline="\n").write(text)
    return f"{seed}: DIFFERENT\n  Python {want}\n  Cypra   {got}"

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
