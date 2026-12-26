"""Random programs about texts, compared with CPython.  python3 random_texts.py FIRST COUNT [-c COMPILER] [-s] [-a] [-k]
 -s: also with CY_GC_STRESS=4096   -a: also the generated C with -fsanitize=undefined,address   -k: keep going after a difference"""
import random, subprocess, sys, os
LITS = ["", "a", "b", " ", "ab", "aa", "abc", ", ", "\n", "x\ty", "e", "0", "7", "42", "-13", "Hello", "world", "aXbXc", "one two", "seven b", "eight by", "nine byte",
  "fourteen bytes", "fifteen  bytes!", "sixteen  bytes!!", "seventeen bytes!!", "a text that is clearly longer than that", "The quick brown fox jumps over the lazy dog",
  "\u00e9", "\u0645\u0631\u062d\u0628\u0627", "\u20ac5", "\U0001f600", "na\u00efve caf\u00e9", "\u0645\u0631\u062d\u0628\u0627 \u0628\u0643\u0645 \u0641\u064a", "stra\u00dfe", "\ufb01n", "a\x00b", "\x00", "  pad  ", "\u00a0x\u2003", "l1\nl2\r\nl3", "a,b,,c", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaab", "aaaaaaaaaaaaaaa"]
class G:
    def __init__(g, seed):
        g.r = random.Random(seed); g.ind = 1; g.out = []; g.n = 0; g.strs = []; g.ints = []; g.lists = []; g.loop = 0; g.fns = False
    def w(g, s): g.out.append("    " * g.ind + s)
    def lit(g): return ascii(g.r.choice(LITS)) if g.r.random() < 0.9 else ascii("".join(g.r.choice("ab ,\u00e9\u0645") for _ in range(g.r.randrange(24))))
    def i(g, d=2):
        r = g.r; k = r.randrange(13) if d > 0 else r.randrange(3)
        if k <= 0: return str(r.choice([0, 1, 2, 3, 5, 7, 8, 14, 15, 16, 17, 20, -1, -2, -5, -16, 100, -100]))
        if k <= 2: return r.choice(g.ints)
        if k == 3: return f"len({g.s(d-1)})"
        if k == 4: return f"{g.s(d-1)}.count({g.s(d-1)})"
        if k == 5: return f"{g.s(d-1)}.find({g.s(d-1)}" + r.choice([")", f", {g.i(0)})"])
        if k == 6: return f"{g.s(d-1)}.rfind({g.s(d-1)})"
        if k == 7: return f"(({g.i(d-1)} + {g.i(d-1)}) % 1000)"
        if k == 8: return f"sum([len(q) for q in {g.l(d-1)}])"
        if k == 9: return f"d2.get({g.s(d-1)}, {g.i(0)})"
        if k == 10: return f"len({g.l(d-1)})"
        if k == 11: return f"sum([ord(q) for q in {g.s(d-1)}]) % 997"
        return f"number({g.s(d-1)})"
    def b(g, d=2):
        r = g.r; k = r.randrange(12)
        if k == 0: return f"{g.s(d-1)} == {g.s(d-1)}"
        if k == 1: return f"{g.s(d-1)} {r.choice(['<', '<=', '>', '>=', '!='])} {g.s(d-1)}"
        if k == 2: return f"{g.s(d-1)} in {g.s(d-1)}"
        if k == 3: return f"{g.s(d-1)}.{r.choice(['startswith', 'endswith'])}({g.s(d-1)})"
        if k == 4: return f"{g.s(d-1)}.{r.choice(['isdigit', 'isalpha', 'isalnum', 'isspace', 'isupper', 'islower'])}()"
        if k == 5: return f"{g.s(d-1)} in {g.l(d-1)}"
        if k == 6: return f"{g.s(d-1)} in {r.choice(['d1', 'd2', 'seen'])}"
        if k == 7: return f"not {g.s(d-1)}"
        if k == 8: return f"o1 is None"
        if k == 9: return f"{g.i(d-1)} < {g.i(d-1)}"
        if k == 10: return f"box.opt is not None and {g.b(d-1) if d > 1 else 'True'}"
        return f"len({g.s(d-1)}) > {g.i(0)}"
    def l(g, d=2):
        r = g.r; k = r.randrange(12) if d > 0 else r.randrange(3)
        if k <= 2: return r.choice(g.lists)
        if k == 3: return f"{g.s(d-1)}.split()"
        if k == 4: return f"{g.s(d-1)}.split({ascii(r.choice([x for x in LITS if x]))}" + r.choice([")", f", {g.i(0)})"])
        if k == 5: return f"{g.s(d-1)}.splitlines()"
        if k == 6: return f"sorted({g.l(d-1)})"
        if k == 7: return f"{g.l(d-1)}[{g.i(0)}:{g.i(0)}]"
        if k == 8: return f"list({g.s(d-1)})"
        if k == 9: return f"[{r.choice(['q', 'q + ' + g.s(0), 'q[1:]', 'q.upper()', 'q * 2', 'f\"<{q}>\"'])} for q in {g.l(d-1) if r.random() < .5 else g.s(d-1)}" + r.choice(["]", f" if q != {g.s(0)}]", " if q]"])
        if k == 10: return f"list({r.choice(['d1', 'd2'])}.keys())"
        return f"[{', '.join(g.s(d-1) for _ in range(r.randrange(1, 4)))}]"
    def s(g, d=2):
        r = g.r
        if d <= 0: return r.choice(g.strs) if r.random() < 0.7 else g.lit()
        k = r.randrange(36)
        if k == 30: return f"show({g.e(d-1)})"
        if k == 31: return f"{g.s(0)}.join([{r.choice(['q', 'q + str(len(q))', 'f\"{q}={len(q)}\"', 'chr(97 + len(q) % 26)', '(q if len(q) > 3 else q + q)', 'q[1:] + \"-\"'])} for q in {g.l(d-1)}{r.choice(['', ' if q', ' if len(q) != 2'])}])"
        if k == 32: return f"{g.s(0)}.join(f\"{{n}}{r.choice([':', '', ' and a longer piece ', chr(0xe9)])}{{n * {r.randrange(9)}}}\" for n in range({r.choice([0, 1, 2, 7, 30])}))"
        if k == 33: return f"({g.s(d-1)} + str({g.i(d-1)}) + {g.s(d-1)} + chr({r.choice([65, 233, 1605, 8364, 128512])} + {g.i(0)} % 5))"
        if k == 34: return f"evtext({g.e(d-1)})"
        if k == 35: return f"text_in(d3.get({g.s(d-1)}))"
        if k <= 4: return r.choice(g.strs)
        if k <= 5: return g.lit()
        if k <= 7: return f"({g.s(d-1)} + {g.s(d-1)})"
        if k == 8: return f"({g.s(d-1)} * {r.choice([-1, 0, 1, 2, 3])})"
        if k <= 10: return f"{g.s(d-1)}[{r.choice(['', g.i(0)])}:{r.choice(['', g.i(0)])}]"
        if k == 11: return f"{g.s(d-1)}[{r.choice(['', g.i(0)])}:{r.choice(['', g.i(0)])}:{r.choice([1, 2, 3, -1, -2, 7])}]"
        if k == 12: return f"char({g.s(d-1)}, {g.i(d-1)})"
        if k == 13: return f"{g.s(d-1)}.{r.choice(['upper', 'lower', 'title', 'capitalize', 'strip', 'lstrip', 'rstrip'])}()"
        if k == 14: return f"{g.s(d-1)}.{r.choice(['strip', 'lstrip', 'rstrip', 'removeprefix', 'removesuffix'])}({g.s(d-1)})"
        if k == 15: return f"{g.s(d-1)}.replace({g.s(d-1)}, {g.s(d-1)}" + r.choice([")", f", {g.i(0)})"])
        if k == 16: return f"{g.s(d-1)}.join({g.l(d-1)})"
        if k == 17: return "f\"" + "".join(r.choice(["{" + r.choice(g.strs) + "}", "{" + r.choice(g.ints) + "}", "{" + r.choice(g.strs) + "!r}", "{" + r.choice(g.strs) + ":>12}", "{" + r.choice(g.strs) + ":*^9.4}", " text ", "{" + r.choice(g.ints) + ":05d}"]) for _ in range(r.randrange(1, 5))) + "\""
        if k == 18: return f"str({g.i(d-1)})"
        if k == 19: return f"repr({g.s(d-1)})"
        if k == 20: return f"({g.s(d-1)} if {g.b(d-1)} else {g.s(d-1)})"
        if k == 21: return f"d1.get({g.s(d-1)}, {g.s(d-1)})"
        if k == 22: return f"{r.choice(['min', 'max'])}({g.s(d-1)}, {g.s(d-1)})"
        if k == 23: return r.choice(["box.name", "pair[0]", "pair[2]", "WORDS[1]", "glob()"])
        if k == 24: return f"{g.s(d-1)}.{r.choice(['ljust', 'rjust', 'center'])}({r.choice([0, 5, 14, 15, 16, 17, 25])}" + r.choice([")", ", '*')", ", '\\u20ac')"])
        if k == 25: return f"{g.s(d-1)}.zfill({r.choice([0, 5, 15, 16, 20])})"
        if k == 26: return f"pick({g.l(d-1)}, {g.i(d-1)})"
        if k == 27: return f"{r.choice(['add', 'both', 'wrap'])}({g.s(d-1)})" if g.fns else g.s(d-1)
        if k == 28: return "(o1 if o1 is not None else " + g.s(d-1) + ")"
        return f"{g.s(d-1)}.encode().decode()"
    def e(g, d=2):
        r = g.r; k = r.randrange(6)
        if k <= 1: return r.choice(["e0", "e1"])
        if k == 2: return f"evs[{g.i(0)} % len(evs)]"
        return f"mk({g.i(0) if r.random() < .3 else r.randrange(5)}, {g.s(max(d-1, 0))}, {g.s(max(d-1, 0))}, {g.i(0)})"
    def cut(g, v): g.w(f"if len({v}) > {g.r.choice([60, 200, 900])}: {v} = {v}[{g.r.choice([0, 1, 3, 30])}:{g.r.choice([5, 15, 16, 17, 40, 58])}]")
    def stmt(g, depth):
        r = g.r; k = r.randrange(43); v = r.choice(g.strs[:5])
        if k == 34: g.w(f"{r.choice(['e0', 'e1'])} = {g.e(2)}"); return
        if k == 35: g.w(f"evs.append({g.e(2)})"); g.w("if len(evs) > 30: evs = evs[20:]"); return
        if k == 36: g.w(f"if len(d3) < 40: d3[{g.s(1)}] = {g.e(1)}"); return
        if k == 37: g.w(f"h = fold(h, str([{g.e(1)} == {g.e(1)}, {g.e(1)} in evs, len({{x for x in evs}})]))"); return
        if k == 38: g.w(f"for ev in evs[:{r.choice([3, 9])}]: h = fold(h, evtext(ev) + show(ev))"); return
        if k == 39: g.w(f"{v} = ''"); g.w(f"{v} += {g.s(2)}"); g.cut(v); return
        if k == 40: g.w(f"{v} = {v} + {g.s(2)} + {g.s(2)}"); g.cut(v); return
        if k >= 41 and g.loop < 1: # rounds that leave garbage, and one thing that gets out of them
            g.w(f"for g1 in range({r.choice([4, 9, 25])}):")
            g.w(f"    tmp = [{g.s(0)}[:30] + str(q * g1) + {ascii(r.choice([' and a longer text', chr(0xe9) * 9 + ' then more of it', '!']))} for q in range({r.choice([3, 6])})]")
            g.w("    where = {t: len(t) for t in tmp}")
            g.w("    made = [mk(q, tmp[q % 3], tmp[(q + 1) % 3], g1) for q in range(5)]")
            g.w("    h = fold(h, tmp[g1 % 3][2:25] + str(where[tmp[0]]) + show(made[g1 % 5]) + str(tmp[1].find('t')))")
            for x in r.sample([f"{v} = tmp[1][3:40]", "e0 = made[1]", "e1 = made[g1 % 5]", f"{v} += tmp[2][:7]", "if len(xs) < 60: xs.append(tmp[2])", "if len(d1) < 50: d1[tmp[0]] = tmp[1]", "if len(evs) < 30: evs.append(made[3])", "box.name = tmp[0] + 'x'", "o1 = tmp[1]", "seen.add(tmp[2])", "pass"], r.choice([0, 1, 1, 2, 3])):
                g.w(f"    if g1 % {r.choice([1, 2, 7])} == {r.choice([0, 0, 1])}: {x}" if not x.startswith("if") else "    " + x)
            g.cut(v); return
        if k >= 41: k = 26
        if k <= 4: g.w(f"{v} = {g.s(3)}"); g.cut(v)
        elif k <= 8: g.w(f"{v} += {g.s(2)}"); g.cut(v)
        elif k == 9: g.w(f"{v} = {v} + {g.s(1)} + {g.s(1)}"); g.cut(v)
        elif k == 10: g.w(f"{r.choice(g.ints[:2])} = {g.i(3)}")
        elif k == 11: x = r.choice(g.lists[:2]); g.w(f"{x} = {g.l(3)}"); g.w(f"if len({x}) > 40: {x} = {x}[:20]")
        elif k <= 13: x = r.choice(g.lists[:2]); g.w(f"if len({x}) < 60: {x}.append({g.s(2)})")
        elif k == 14: x = r.choice(g.lists[:2]); g.w(f"if len({x}) > 2: {x}[{g.i(1)} % len({x})] = {g.s(2)}")
        elif k == 15: x = r.choice(g.lists[:2]); g.w(r.choice([f"{x}.sort()", f"{x}.reverse()", f"{x}.insert(1, {g.s(1)})", f"if {x}: {v} = {x}.pop()", f"{x}.sort(key=lambda q: (len(q), q))", f"{x} = sorted({x}, reverse=True)"]))
        elif k <= 17: g.w(f"if len(d1) < 50: d1[{g.s(2)}] = {g.s(2)}")
        elif k == 18: g.w(f"key = {g.s(2)}"); g.w("d2[key] = d2.get(key, 0) + 1"); g.w("if len(d2) > 60: d2 = {}")
        elif k == 19: g.w(f"key = {g.s(2)}"); g.w(r.choice(["if key in d1: del d1[key]", "seen.add(key)", "seen.discard(key)", "d2.pop(key, 0)"]))
        elif k == 20: g.w(f"box.name {r.choice(['=', '+='])} {g.s(2)}"); g.w("box.name = box.name[-70:]")
        elif k == 21: g.w(r.choice(["box.opt = None", f"box.opt = {g.s(2)}", f"o1 = {g.s(2)}", "o1 = None", "o1 = d1.get(" + g.s(1) + ")", "o1 = box.opt"]))
        elif k == 22: g.w("if o1 is not None:"); g.w(f"    {v} += o1[:9]"); g.w("    o1 += 'z'"); g.w("    if len(o1) > 90: o1 = o1[2:20]")
        elif k == 23: g.w(f"pair = ({g.s(1)}, {g.i(1)}, {g.s(1)})"); g.w("p0, p1, p2 = pair"); g.w("h = fold(h, p0 + p2)")
        elif k == 24: g.w("try:"); g.w(f"    if {g.b(1)}: raise ValueError({g.s(2)})"); g.w(f"    {v} = {g.s(1)}[{g.i(0)}]"); g.w("except ValueError as err:"); g.w(f"    {v} = str(err)[:50]"); g.w("except IndexError as err2:"); g.w(f"    {v} += '!'"); g.cut(v)
        elif k == 25: x = r.choice(g.strs[:5]); g.w(f"{v}, {x} = {x}, {v}")
        elif k == 26: g.w(f"h = fold(h, {g.s(3)})")
        elif k == 27: g.w(f"h = fold(h, str({g.l(2)}))")
        elif k == 28: g.w(f"h = fold(h, str([{g.b(2)}, {g.b(2)}, {g.i(2)}]))")
        elif k == 29 and depth > 0 and g.loop < 2:
            g.n += 1; c = f"c{g.n}"; g.w(f"for {c} in {r.choice([g.s(1), g.l(1)])}[:{r.choice([3, 8, 20])}]:")
            g.strs.append(c); g.loop += 1; g.block(depth - 1); g.loop -= 1; g.strs.remove(c)
        elif k == 30 and depth > 0 and g.loop < 2:
            g.n += 1; c = f"i{g.n}"; g.w(f"for {c} in range({r.choice([2, 5, 12])}):")
            g.ints.append(c); g.loop += 1; g.block(depth - 1); g.loop -= 1; g.ints.remove(c)
        elif k == 31 and depth > 0: g.w(f"if {g.b(2)}:"); g.block(depth - 1); g.w("else:"); g.block(depth - 1)
        elif k == 32:
            g.w(f"match {g.s(1)}:")
            for x in r.sample(LITS, 5): g.w(f"    case {ascii(x)}: {v} += {g.lit()}")
            g.w(f"    case _: h = (h * 3 + 1) % 1000003")
        else: g.w(f"for part in parts({g.s(1)}, {ascii(r.choice([' ', ',', 'a', 'X']))}): h = fold(h, part)")
    def block(g, depth):
        g.ind += 1
        for _ in range(g.r.randrange(1, 4)): g.stmt(depth)
        g.ind -= 1
    def program(g):
        r = g.r
        names = ["s0", "s1", "s2", "s3", "s4"]
        g.out.append("#HEAD"); g.out.append(HEAD)
        for f in range(3):
            g.out.append(f"def work{f}(s0: str, s1: str, xs: list[str], h: int) -> int:")
            g.w("s2 = ''"); g.w(f"s3 = {g.lit()}"); g.w("s4 = s0 + s1"); g.w("n0 = len(s0)"); g.w("n1 = 3"); g.w("ys: list[str] = []")
            g.w("d1: dict[str, str] = {}"); g.w("d2: dict[str, int] = {}"); g.w("seen: set[str] = set()"); g.w("box = Box(s1)"); g.w("o1: str | None = None"); g.w("pair = (s0, 1, s1)"); g.w("key = ''"); g.w("e0 = mk(1, s0, s1, 3)"); g.w("e1 = mk(0, s1, s0, n0)"); g.w("evs = [e0, e1, mk(3, s0, s1, 5)]"); g.w("d3: dict[str, Ev] = {}")
            g.strs = names[:]; g.ints = ["n0", "n1"]; g.lists = ["xs", "ys"]
            g.w("held = s1"); g.w("def add(q: str) -> str:"); g.w("    nonlocal held"); g.w("    held += q"); g.w("    if len(held) > 80: held = held[40:]"); g.w("    return held")
            g.w("def both(q: str) -> str: return s0[:4] + q + s0[-3:]")
            g.fns = True
            for _ in range(r.randrange(14, 26)): g.stmt(2)
            g.fns = False
            g.w("for q in names_of(s0, s1, s2, s3, s4, held, box.name): h = fold(h, q)")
            g.w("print(h, repr(s2), repr(s4), len(d1), len(d2), sorted(seen)[:3], box.opt, o1, pair)")
            g.w("print(xs[:6], ys[-6:], sorted(d1.items())[:4], sorted(d2.items())[:4])"); g.w("print(show(e0), show(e1), [show(x) for x in evs[-5:]], sorted((x, show(y)) for x, y in d3.items())[:4])"); g.w("return h")
        g.out.append(f"start = [{', '.join(g.lit() for _ in range(6))}]")
        g.out.append("h = 0\nfor turn in range(6):\n    a, b = start[turn], start[(turn * 5 + 1) % 6]\n    h = work0(a, b, start[:], h)\n    h = work1(b, a * 3, start[1:], h)\n    h = work2(a + b, b, [b, a, b + a], h)\nprint(h)")
        return "\n".join(g.out) + "\n"
HEAD = '''def fold(h: int, s: str) -> int:
    for c in s: h = (h * 31 + ord(c)) % 1000000007
    return (h * 31 + len(s) + 7) % 1000000007
def char(s: str, i: int) -> str: return s[i % len(s)] if s else ""
def pick(xs: list[str], i: int) -> str: return xs[i % len(xs)] if xs else "none"
def wrap(s: str) -> str: return "<" + s + ">"
def number(s: str) -> int:
    try: return int(s)
    except ValueError: return -7
def parts(s: str, sep: str):
    word = ""
    for c in s:
        if c == sep:
            yield word
            word = ""
        else: word += c
    yield word
def names_of(*names: str) -> list[str]: return [n for n in names]
WORDS = ["first", "the second word of them", "third"]
count = [0]
def glob() -> str:
    count[0] += 1
    return WORDS[count[0] % 3][:count[0] % 19]
class Box:
    name: str
    opt: str | None = None
    def __init__(self, name: str): self.name = name
'''
CYPRA = '''enum Ev:
    Say(n: int, t: str)
    Two(a: str, b: str)
    Num(x: float, y: int)
    Opt(o: str?, f: bool)
    Nothing
def mk(k: int, s: str, t: str, n: int) -> Ev:
    k = k % 5
    if k == 0: return Ev.Say(n, s)
    if k == 1: return Ev.Two(s, t)
    if k == 2: return Ev.Num(n * 0.5, n)
    if k == 3: return Ev.Opt(s if n % 2 == 1 else None, n > 3)
    return Ev.Nothing
def show(e: Ev) -> str:
    match e:
        case Say(n, t): return f"{n}:{t}"
        case Two(a, b): return a + "/" + b
        case Num(x, y): return f"{x} {y}"
        case Opt(o, f): return f"{o} {f}"
        case Nothing: return "-"
def evtext(e: Ev) -> str:
    match e:
        case Say(_, t): return t
        case Two(_, b): return b
        case Opt(o, _): return o if o is not None else "no"
        case _: return ""
def text_in(e: Ev?) -> str: return "none" if e is None else evtext(e)
'''
PY = '''Ev = tuple
def mk(k, s, t, n):
    k = k % 5
    if k == 0: return ("Say", n, s)
    if k == 1: return ("Two", s, t)
    if k == 2: return ("Num", n * 0.5, n)
    if k == 3: return ("Opt", s if n % 2 == 1 else None, n > 3)
    return ("Nothing",)
def show(e):
    k = e[0]
    if k == "Say": return f"{e[1]}:{e[2]}"
    if k == "Two": return e[1] + "/" + e[2]
    if k == "Nothing": return "-"
    return f"{e[1]} {e[2]}"
def evtext(e):
    k = e[0]
    if k in ("Say", "Two"): return e[2]
    if k == "Opt": return e[1] if e[1] is not None else "no"
    return ""
def text_in(e): return "none" if e is None else evtext(e)
'''
RT = "gc.c str.c os.c"
def run(cmd, env=None, t=60):
    try: r = subprocess.run(cmd, capture_output=True, text=True, timeout=t, env={**os.environ, **(env or {})}, errors="surrogateescape")
    except subprocess.TimeoutExpired: return "timeout", ""
    return r.returncode, r.stdout + ("" if r.returncode == 0 else "\n" + r.stderr[-1500:])
if __name__ == "__main__":
    a = sys.argv[1:]; first, count = int(a[0]), int(a[1]); comp = os.path.abspath(a[a.index("-c") + 1] if "-c" in a else os.environ.get("CYPRA", "build/bin/cypra"))
    os.makedirs("fz", exist_ok=True); bad = skipped = 0
    env = {"PYTHONIOENCODING": "utf-8:surrogateescape"}
    for seed in range(first, first + count):
        p = f"fz/t{seed}.cyp"; text = G(seed).program(); open(p, "w", encoding="utf-8").write(text.replace("#HEAD", CYPRA, 1)); py = f"fz/t{seed}.py"; open(py, "w", encoding="utf-8").write(text.replace("#HEAD", PY, 1))
        c0, want = run(["python3", py], env); os.remove(py)
        if c0 != 0: skipped += 1; print("python", seed, want[-300:]); continue
        tries = [("normal", {})] + ([("stress", {"CY_GC_STRESS": "4096"})] if "-s" in a else [])
        ok = True
        for name, e in tries:
            c1, got = run([comp, "run", p], {**env, **e})
            if c1 != 0 or got != want:
                ok = False; bad += 1; x, y = want.split("\n"), got.split("\n")
                at = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)))
                print(f"DIFFERENT seed {seed} {name}: exit {c1}, line {at + 1}\n  want {x[at][:600] if at < len(x) else ''}\n  got  {y[at][:600] if at < len(y) else ''}", flush=True)
                if c1 != 0: print("\n".join(got.split("\n")[-8:])[:900])
                break
        if ok and "-a" in a:
            c, code = run([comp, "run", "--emit-c", p], env); open("fz/x.c", "w").write(code)
            c, o = run(["sh", "-c", f"gcc -std=gnu17 -O1 -w -fsanitize=undefined,address -fno-sanitize-recover=undefined -fno-math-errno -ffp-contract=off -Iruntime fz/x.c fz/str.o fz/gc.o fz/os.o -lm -o fz/x"], t=120)
            if c != 0: print("sanitizer build", seed, o[:300]); continue
            c1, got = run(["fz/x"], {**env, "ASAN_OPTIONS": "detect_stack_use_after_return=0:detect_leaks=0:handle_segv=0", "CY_GC_STRESS": "20000"})
            if c1 != 0 or got != want: bad += 1; print(f"SANITIZER seed {seed}: exit {c1}\n{got[-1200:]}", flush=True)
        if ok: os.remove(p)
        if bad and "-k" not in a: break
    print(f"{count} programs from {first}: {bad} different, {skipped} skipped")
