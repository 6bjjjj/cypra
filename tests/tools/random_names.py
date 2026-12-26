"""random_names.py CYPRA [-n CASES] [-s SEED] [-j JOBS] [--all] [--keep FOLDER] [words]      is a variable set here or not? Compared with CPython.

The rule that it proves: a name has a value from the end of the statement or expression that sets it, whichever that is, until `del`; whoever reads it before gets NameError or
UnboundLocalError with the words of CPython, or the program is refused with a message.
A case is one way to set a name (=, :=, for, with, except, import, del, match, def, global, nonlocal ...), one way to read it, and one place of the two (before, behind, in a loop, in a
branch, in a function that stands before it ...), in a function, in a module or in a nested function. --all runs every case, otherwise a random choice. `words` choose cases by name.
Refused cases are counted by their message; a case that runs has to print what CPython prints."""
import collections, concurrent.futures as cf, itertools, os, random, re, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''def flag(n: int) -> bool: return len("x" * n) > 0
def fail(c: bool):
    if c: raise ValueError("no")
class Manager:
    def __enter__(self) -> int: return 5
    def __exit__(self, a, b, c) -> None: pass
def out(*a) -> None: print(*a)
yes, never = flag(1), flag(0)
zero = len("")
nothing: list[int] = []
'''
I = lambda s: ["    " + x for x in s]
# V: the name. Behind it is an int, if nothing else is said.
SETS = {
    "assign": ["V = 5"], "annotated": ["V: int = 5"], "unpack": ["V, V_w = 5, 6"], "unpack list": ["[V, V_w] = [5, 6]"], "unpack star": ["V, *V_w = [5, 6, 7]"], "chained": ["V_w = V = 5"],
    "walrus": ["(V := 5)"], "walrus if": ["if (V := 5) > 100: pass"], "walrus and": ["if yes and (V := 5) > 100: pass"], "walrus or": ["if yes or (V := 5) > 100: pass"],
    "walrus while": ["while (V := 5) < 0: pass"], "walrus call": ["out((V := 5))"], "walrus list": ["V_w = [q for q in [4, 5] if (V := q) > 0]"], "walrus twice": ["V_w = (V := 4) + (V := 5)"], "walrus ternary": ["V_w = (V := 5) if yes else 0"],
    "walrus any": ["V_w = any((V := q) > 3 for q in [2, 5])"], "walrus sum": ["V_w = sum((V := q) for q in [2, 5])"], "walrus dict": ["V_w = {q: (V := q + 1) for q in [3, 4]}"], "walrus no list": ["V_w = [q for q in nothing if (V := q) > 0]"],
    "walrus nested list": ["V_w = [[(V := q) for q in [r, 5]] for r in [1, 2]]"], "walrus text": ["V_w = f'{(V := 5)}'"], "retyped": ["V = 5", "V = 6.5", "V = 5"], "annotated twice": ["V = 4", "V: int = 5"],
    "walrus itself": ["(V := V + 1)"], "walrus itself and": ["if (V := V) == 0 and yes: pass"], "itself": ["V = V + 1"], "aug": ["V += 1"], "swap": ["V, V_w = 5, V"],
    "for": ["for V in [4, 5]: pass"], "for nothing": ["for V in nothing: pass"], "for range": ["for V in range(3, 6): pass"], "for no range": ["for V in range(zero): pass"], "for pairs": ["for V, V_w in [(5, 6)]: pass"],
    "for enumerate": ["for V, V_w in enumerate([7, 8]): pass"], "for break": ["for V in [5, 6]: break"], "for text": ["for V_w in 'ab': V = 5"],
    "with": ["with Manager() as V: pass"], "with body": ["with Manager() as V_w: V = 5"],
    "match": ["match 5:", "    case V: pass"], "match list": ["match [5, 6]:", "    case [V, _]: pass"], "match no": ["match [5, 6]:", "    case [V]: pass", "    case _: pass"], "match guard": ["match 5:", "    case V if V > 9: pass", "    case _: pass"],
    "del": ["V = 5", "del V"], "del again": ["V = 4", "del V", "V = 5"], "del in branch": ["V = 5", "if yes: del V"], "del in other branch": ["V = 5", "if never: del V"],
    "try": ["try: V = 5", "except ValueError: pass"], "try fails": ["try:", "    fail(yes)", "    V = 5", "except ValueError: pass"], "try fails later": ["try:", "    V = 5", "    fail(yes)", "except ValueError: pass"], "handler": ["try: fail(yes)", "except ValueError: V = 5"],
    "try else": ["try: fail(never)", "except ValueError: pass", "else: V = 5"], "finally": ["try: pass", "finally: V = 5"], "loop else": ["for V_w in nothing: pass", "else: V = 5"],
    "nested function": ["def V_set():", "    SCOPE V", "    V = 5", "V_set()"], "nested walrus": ["def V_set():", "    SCOPE V", "    if (V := 5) > 100: pass", "V_set()"], "nested for": ["def V_set():", "    SCOPE V", "    for V in [4, 5]: pass", "V_set()"],
    # names of other things
    "except": ["try: fail(yes)", "except ValueError as V: out('caught', V)"], "import": ["import math as V"], "import from": ["from math import pi as V"], "def": ["def V() -> int: return 5"], "class": ["class V: pass"],
}
OTHER = {"except": ["out(str(V))"], "import": ["out(V.sqrt(4.0))"], "import from": ["out(V > 3.0)"], "def": ["out(V())"], "class": ["out(V() is None)"]}
READS = {
    "print": ["out(V)"], "expression": ["out(V + 1)"], "text": ["out(f'{V}')"], "aug": ["V += 1", "out(V)"], "walrus": ["out((V := V + 1), V)"], "itself": ["V = V + 1", "out(V)"], "comprehension": ["out([V + q for q in [1, 2]])"],
    "if": ["if V > 3: out('more')", "else: out('less')"], "ternary": ["out(1 if V > 3 else 2)"], "short": ["out(yes and V > 3)"], "not needed": ["out(never and V > 3)"], "compare": ["out(0 < V < 9)"], "index": ["out([1, 2, 3, 4, 5, 6, 7][V])"],
    "nested": ["def V_look() -> int: return V", "out(V_look())"], "lambda": ["out((lambda: V)())"], "default": ["def V_look(a: int = V) -> int: return a", "out(V_look())"], "del": ["del V", "out('gone')"], "range": ["out(len(range(V)))"],
    "call": ["out(abs(V), max(V, 2))"], "list": ["out([V, V])"], "tuple": ["out((V, 1))"], "in": ["out(V in [5, 6])"], "while": ["while V < 0: pass", "out('done')"], "for": ["for V_q in range(V): pass", "out('counted')"], "copy": ["V_c = V", "out(V_c)"],
    "after aug of another": ["V_c = 1", "V_c += V", "out(V_c)"], "store": ["V_c = [0]", "V_c[0] = V", "out(V_c)"], "is": ["out(V == 5)"],
}
def safe(read): return ["try:"] + I(read) + ["except NameError as V_e: out(type(V_e).__name__, V_e)"]
PLACES = {
    "behind": lambda s, r: s + r, "before": lambda s, r: r + s, "if true": lambda s, r: ["if yes:"] + I(s) + r, "if false": lambda s, r: ["if never:"] + I(s) + r, "both branches": lambda s, r: ["if yes:"] + I(s) + ["else:"] + I(s) + r,
    "loop": lambda s, r: ["for V_i in range(3):"] + I(["if V_i > 0:"] + I(r) + s), "loop before": lambda s, r: ["for V_i in range(2):"] + I(r + s), "loop last": lambda s, r: ["for V_i in range(3):"] + I(["if V_i == 2:"] + I(s)) + r, "no rounds": lambda s, r: ["for V_i in range(zero):"] + I(s) + r,
    "loop in the middle": lambda s, r: ["for V_i in range(3):"] + I(["if V_i == 1:"] + I(s) + ["else:"] + I(r)), "while": lambda s, r: ["while yes:"] + I(s + ["break"]) + r, "loop and behind": lambda s, r: ["for V_i in range(2):"] + I(s + r) + r,
    "try": lambda s, r: ["try:"] + I(s) + ["except ValueError: pass"] + r, "try fails": lambda s, r: ["try:"] + I(["fail(yes)"] + s) + ["except ValueError: pass"] + r, "twice": lambda s, r: s + s + r, "set and del": lambda s, r: s + ["del V"] + r, "del and again": lambda s, r: s + ["del V"] + s + r,
    "del in the loop": lambda s, r: s + ["for V_i in range(2):"] + I(r + ["del V"]), "del at the end": lambda s, r: ["for V_i in range(2):"] + I(s + r + ["del V"]), "del and set in a loop": lambda s, r: s + ["for V_i in range(3):"] + I(r + ["del V"] + s) + r,
    "read twice": lambda s, r: s + r + r, "with": lambda s, r: ["with Manager() as V_m:"] + I(s) + r,
    # a function that stands before the name gets its value
    "function before": lambda s, r: ["def V_f():"] + I(r) + s + ["V_f()"], "function too early": lambda s, r: ["def V_f():"] + I(r) + ["V_f()"] + s + ["V_f()"], "function and branch": lambda s, r: ["def V_f():"] + I(r) + ["if never:"] + I(s) + ["V_f()"],
    "function and loop": lambda s, r: ["def V_f():"] + I(r) + ["for V_i in range(3):"] + I(["if V_i == 1:"] + I(s) + ["V_f()"]),
}
BINDS = {"aug", "walrus", "itself", "del"}     # reading them in a function of their own would make another variable there
SCOPES = ["function", "module", "nested"]

def cases():
    for s, r, p, c in itertools.product([*SETS], [*READS] + ["other"], PLACES, SCOPES):
        if (r == "other") != (s in OTHER): continue
        if p.startswith("function") and r in BINDS: continue
        yield s, r, p, c
def text(n, case):
    s, r, p, c = case; body = PLACES[p](SETS[s], safe(OTHER[s] if r == "other" else READS[r])); name = f"v{n}"
    body = [re.sub(r"\bV(?=_|\b)", name, x).replace("SCOPE", "global" if c == "module" else "nonlocal") for x in body]
    # `nonlocal x` needs a statement of the function around it that sets x
    if "nonlocal" in "\n".join(body) and not re.search(rf"^(    )?{name}(,.*)? [+:]?=|for {name}\b", "\n".join(body), re.M): body.append(f"if never: {name} = 0")
    # a raised error of the other parts ends the case, not the program
    end = ["except NameError as e: out('ended', type(e).__name__, e)"]
    if c == "module": return ["try:"] + I(body) + [f"except NameError as v{n}_x: out('ended', type(v{n}_x).__name__, v{n}_x)"] if s in ("walrus itself", "walrus itself and", "itself", "aug", "swap", "del in branch") or "del" in p or r == "del" else body
    if c == "function": return [f"def case{n}():"] + I(body) + [f"try: case{n}()"] + end
    return [f"def case{n}():"] + I([f"def inner{n}():"] + I(body) + [f"inner{n}()"]) + [f"try: case{n}()"] + end

def main():
    a = sys.argv[1:]
    def opt(n, d):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return type(d)(v)
        return d
    count, seed, jobs, keep = opt("-n", 400), opt("-s", 1), opt("-j", 4), opt("--keep", ""); every = "--all" in a; a = [x for x in a if x != "--all"]
    if not a: sys.exit(__doc__)
    cypra, words = str(Path(a[0]).resolve()), a[1:]; todo = [c for c in cases() if all(any(w == x or w in x.split(" ") for x in c) for w in words)]
    if not every and count < len(todo): todo = random.Random(seed).sample(todo, count)
    env = dict(os.environ, PYTHONUTF8="1"); refused, wrong, dead = collections.Counter(), [], 0; example = {}
    with tempfile.TemporaryDirectory(prefix="rnam", ignore_cleanup_errors=True) as d:
        def run(cmd, limit=300):
            try: p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=limit, env=env, stdin=subprocess.DEVNULL); return p.returncode, p.stdout, p.stderr
            except subprocess.TimeoutExpired: return -99, "", "does not end"
        def put(name, body): f = Path(d) / name; f.write_text(HEAD + "\n".join(body) + "\n", encoding="utf-8"); return str(f)
        def python(n):
            t = text(n, todo[n]); p = run([sys.executable, put(f"c{n}.py", t)], 60); return n, t, p
        def check(n): p = run([cypra, "check", put(f"c{n}.cyp", text(n, todo[n]))], 120); return n, p[0], (p[1] + p[2])
        pool = cf.ThreadPoolExecutor(jobs); good, want = [], {}
        for n, t, p in pool.map(python, range(len(todo))):
            if p[0]: dead += 1; continue                                    # CPython does not take it (a SyntaxError), or it ends with an error of another kind
            want[n] = p[1]
        for n, code, t in pool.map(check, sorted(want)):
            if code:
                m = re.search(r"error: (.*)", t); m = re.sub(r"\bv\d+", "V", m[1] if m else t[:200]); k = "INTERNAL " + m if "internal" in t.lower() or not m else m; refused[k] += 1; example.setdefault(k, todo[n])
            else: good.append(n)
        def group(g):
            mark = sum([[f"out('case {n}')"] + text(n, todo[n]) for n in g], []); f = put(f"g{g[0]}.cyp", mark); p = run([cypra, "run", f], 600)
            got = {int(x): y for x, y in re.findall(r"^case (\d+)\n((?:(?!case \d).*\n?)*)", p[1], re.M)}
            if (p[0] or len(got) < len(g)) and len(g) > 1:                  # one of them ends the program or cannot be compiled: each half on its own
                h = len(g) // 2; return group(g[:h]) + group(g[h:])
            return [(n, got.get(n, "") + (f"exit {p[0]} {p[2][-600:]}" if p[0] else "")) for n in g]
        for r in pool.map(group, [good[i:i + 40] for i in range(0, len(good), 40)]):
            wrong += [(n, g) for n, g in r if g != want[n]]
    for n, g in wrong[:60]: print("DIFFERS", " | ".join(todo[n])); print("   python " + repr(want[n])[:300]); print("   here   " + repr(g)[:600])
    if keep:
        Path(keep).mkdir(parents=True, exist_ok=True)
        for n, g in wrong: (Path(keep) / f"c{n}.cyp").write_text(HEAD + "\n".join(text(n, todo[n])) + "\n", encoding="utf-8")
    print(f"{len(todo)} cases: {len(good) - len(wrong)} the same, {len(wrong)} differ, {sum(refused.values())} refused, {dead} that CPython does not take")
    for k, n in refused.most_common(): print(f"  {n:5} refused: {k[:170]}      e.g. {' | '.join(example[k])}")
    sys.exit(bool(wrong))
if __name__ == "__main__": main()
