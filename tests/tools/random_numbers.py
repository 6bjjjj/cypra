"""Random programs about numbers: int near the ends of its range, all small whole numbers, shifts, division and powers with every sign, floats with inf, nan and -0.0,
loops with odd steps, slices, lists that change under a loop. A program is a tree with two texts: one for Cypra and one for CPython, in which every operation tests that
its result fits. So an OverflowError has to come in exactly the same place. The first difference is made as small as possible and shown.

usage: python tests/tools/random_numbers.py CYPRA FIRST_SEED END_SEED [-j JOBS] [-m MODE,MODE...] [-f FUNCTIONS] [-k FOLDER]        needs CYPRA_STD
   modes: on, native, debug, basic (no AVX2), loops, lists, values (these optimisations off), off:NAME (CYPRA_OFF=NAME); default: on, and two others by turns
   FOLDER keeps the small programs (default: a new folder for temporary files)"""
import concurrent.futures as cf, copy, os, random, shutil, subprocess, sys, tempfile, threading, time

KIND = {"int": (-2 ** 63, 2 ** 63 - 1), "i8": (-128, 127), "i16": (-2 ** 15, 2 ** 15 - 1), "i32": (-2 ** 31, 2 ** 31 - 1), "u8": (0, 255), "u16": (0, 2 ** 16 - 1), "u32": (0, 2 ** 32 - 1), "u64": (0, 2 ** 64 - 1)}
SMALL = [k for k in KIND if k != "int"]
MODES = {"on": ([], {}), "native": (["--native"], {}), "debug": (["--debug"], {}), "basic": ([], {"CYPRA_CPU": "basic"}), "loops": ([], {"CYPRA_LOOPS": "off"}), "lists": ([], {"CYPRA_LISTS": "off"}), "values": ([], {"CYPRA_VALUES": "off"})}
# what the text for CPython begins with
HEAD = '''import math
K = {"int": (-2 ** 63, 2 ** 63 - 1), "i8": (-128, 127), "i16": (-2 ** 15, 2 ** 15 - 1), "i32": (-2 ** 31, 2 ** 31 - 1), "u8": (0, 255), "u16": (0, 2 ** 16 - 1), "u32": (0, 2 ** 32 - 1), "u64": (0, 2 ** 64 - 1)}
B = {"int": 64, "i8": 8, "i16": 16, "i32": 32, "u8": 8, "u16": 16, "u32": 32, "u64": 64}
def ck(v, k="int"):
    if K[k][0] <= v <= K[k][1]: return v
    raise OverflowError("integer overflow")
def sm(vs):
    t = 0
    for v in vs: t = ck(t + v)
    return t
def wr(v, k="int"):
    v &= (1 << B[k]) - 1
    return v - (1 << B[k]) if K[k][0] and v > K[k][1] else v
def shl(a, n, k="int"):
    if k in ("int", "i8", "i16", "u8", "u16"):
        if n < 0: raise ValueError("negative shift count")
        if n > 200 and a: raise OverflowError("integer overflow")
        return ck(a << n) if a else 0
    if not 0 <= n < B[k]: raise ValueError("shift count")
    return wr(a << n, k)
def shr(a, n, k="int"):
    if k != "int" and not 0 <= n < B[k]: raise ValueError("shift count")
    return a >> min(n, 100)
def pw(a, n):
    if n < 0: raise ValueError("negative exponent") if a else ZeroDivisionError("0 to a negative power")
    if n > 70 and abs(a) > 1: raise OverflowError("integer overflow")
    return ck(a ** n if abs(a) > 1 else 1 if n == 0 or a == 1 else 0 if a == 0 else 1 - 2 * (n & 1))
def fpw(x, n):          # x ** 2, x ** 0.5 the root, x ** -1 is 1 / x
    if n == 2: return x ** 2          # too large raises, x * x would be inf
    if n == -1 and x and x == x and math.isinf(1 / x): raise OverflowError("(34, 'Numerical result out of range')")          # as x ** -1.0 of CPython, not as 1 / x
    if n == -1: return 1 / x
    if x < 0 and x != float("-inf"): raise ValueError("fractional power")
    return math.sqrt(abs(x)) if x == x else x
'''

# ---------------------------------------------------------------- trees. An expression: [operation, type, parts ...]
def cypra(e):
    o, t = e[0], e[1]; a = [cypra(x) if isinstance(x, list) else x for x in e[2:]]
    if o == "lit": return lit(a[0], t)
    if o == "var": return a[0]
    if o == "bin": return f"({a[1]} {a[0]} {a[2]})"
    if o in ("cmp", "logic"): return f"({a[1]} {a[0]} {a[2]})"
    if o == "not": return f"(not {a[0]})"
    if o == "conv": return f"{t}({a[0]})"
    if o == "un": return f"({a[0]}{a[1]})"
    if o == "if": return f"({a[1]} if {a[0]} else {a[2]})"
    if o == "call": return f"{a[0]}({', '.join(a[1:])})"
    if o == "at": return f"{a[0]}[{a[1]}]"
    if o == "part": return f"{a[0]}({a[1]}[{a[2]}:{a[3]}:{a[4]}])" if a[4] else f"{a[0]}({a[1]}[{a[2]}:{a[3]}])"
    if o == "pair": return f"{a[0]}({a[1]}, {a[2]})[{a[3]}]"
    raise ValueError(o)
def lit(v, t):
    if t == "float": return f'float("{v!r}")' if v != v or v in (float("inf"), float("-inf")) else f"({v!r})"
    if t == "bool": return repr(v)
    s = "(-9223372036854775807 - 1)" if v == -2 ** 63 else f"({v})" if v < 0 else str(v)
    return s if t == "int" else f"{t}({s})"
def python(e):
    o, t = e[0], e[1]
    if o == "lit": return f'float("{e[2]!r}")' if t == "float" else f"({e[2]!r})"
    a = [python(x) if isinstance(x, list) else x for x in e[2:]]
    if o == "var": return a[0]
    if o == "bin":
        op, x, y = a; k = e[3][1]
        if op == "<<": return f"shl({x}, {y}, '{k}')"
        if op == ">>": return f"shr({x}, {y}, '{k}')"
        if op == "**" and t == "int": return f"pw({x}, {y})"
        if op in ("+%", "-%", "*%"): return f"wr({x} {op[0]} {y}, '{t}')"
        if op == "**": return f"fpw({x}, {y})"
        if t == "float" or op in "&|^": return f"({x} {op} {y})"
        return f"ck({x} {op} {y}, '{t}')"
    if o in ("cmp", "logic"): return f"({a[1]} {a[0]} {a[2]})"
    if o == "not": return f"(not {a[0]})"
    if o == "conv": return f"float({a[0]})" if t == "float" else f"ck(int({a[0]}), '{t}')"
    if o == "un": return f"({a[0]}{a[1]})" if t == "float" else f"wr(~{a[1]}, '{t}')" if a[0] == "~" else f"ck(-{a[1]}, '{t}')"
    if o == "if": return f"({a[1]} if {a[0]} else {a[2]})"
    if o == "call": return f"{a[0]}({', '.join(a[1:])})" if t in ("float", "bool") else f"ck({a[0]}({', '.join(a[1:])}), '{t}')"
    if o == "at": return f"{a[0]}[{a[1]}]"
    if o == "part":
        part = f"{a[1]}[{a[2]}:{a[3]}:{a[4]}]" if a[4] else f"{a[1]}[{a[2]}:{a[3]}]"
        if t == "float": return f"float({a[0]}({part}))"      # the sum of no floats is 0.0
        return f"sm({part})" if a[0] == "sum" else f"ck({a[0]}({part}))"      # every addition has to fit, not only the result
    if o == "pair": x = f"{a[0]}({a[1]}, {a[2]})[{a[3]}]"; return x if t == "float" else f"[ck(v) for v in {a[0]}({a[1]}, {a[2]})][{a[3]}]"
    raise ValueError(o)
# A statement: ["set", name, type, e], ["aug", name, type, op, e], ["put", list, type, index, e], ["if", c, [..], [..]], ["for", i, lo, hi, step, [..]], ["each", v, list, [..]], ["both", i, v, list, [..]],
# ["while", name, c, [..]], ["add", list, type, e], ["pop", list, index], ["cut", list, type, lo, hi, list, lo, hi], ["try", [..], [..]], ["break"], ["skip"], ["say", e]
def text(b, ind, f):
    p = "    " * ind; out = []
    for s in b:
        o = s[0]
        if o == "set": out.append(f"{p}{s[1]} = {f(s[3])}")
        elif o == "aug": out.append(f"{p}{s[1]} {s[3]}= {f(s[4])}" if f is cypra else f"{p}{s[1]} = {f(['bin', s[2], s[3], ['var', s[2], s[1]], s[4]])}")
        elif o == "put": out.append(f"{p}{s[1]}[{f(s[3])}] = {f(s[4])}")
        elif o == "putaug": out.append(f"{p}{s[1]}[{f(s[3])}] {s[4]}= {f(s[5])}" if f is cypra else f"{p}i_ = {f(s[3])}; {s[1]}[i_] = {f(['bin', s[2], s[4], ['at', s[2], s[1], ['var', 'int', 'i_']], s[5]])}")
        elif o == "if": out += [f"{p}if {f(s[1])}:", *(text(s[2], ind + 1, f) or [p + "    pass"])] + ([p + "else:", *text(s[3], ind + 1, f)] if s[3] else [])
        elif o == "for": out += [f"{p}for {s[1]} in range({f(s[2])}, {f(s[3])}, {f(s[4])}):" if s[4] else f"{p}for {s[1]} in range({f(s[2])}, {f(s[3])}):", *(text(s[5], ind + 1, f) or [p + "    pass"])]
        elif o == "each": out += [f"{p}for {s[1]} in {s[2]}:", *(text(s[3], ind + 1, f) or [p + "    pass"])]
        elif o == "both": out += [f"{p}for {s[1]}, {s[2]} in enumerate({s[3]}):", *(text(s[4], ind + 1, f) or [p + "    pass"])]
        elif o == "while": out += [f"{p}{s[1]} = 0", f"{p}while {s[1]} < 40 and {f(s[2])}:", f"{p}    {s[1]} += 1", *text(s[3], ind + 1, f)]
        elif o == "add": out.append(f"{p}if len({s[1]}) < 60: {s[1]}.append({f(s[3])})")
        elif o == "pop": out.append(f"{p}if len({s[1]}) > 1: {s[1]}.pop({f(s[2])})")
        elif o == "cut": out.append(f"{p}if len({s[1]}) + len({s[5]}) < 90: {s[1]}[{f(s[3])}:{f(s[4])}] = {s[5]}[{f(s[6])}:{f(s[7])}]")
        elif o == "try": out += [f"{p}try:", *(text(s[1], ind + 1, f) or [p + "    pass"]), f"{p}except (ArithmeticError, ValueError, IndexError) as e_:", f'{p}    print("caught", type(e_).__name__)', *text(s[2], ind + 1, f)]
        elif o == "break": out.append(p + "break")
        elif o == "skip": out.append(p + "continue")
        elif o == "say": out.append(f"{p}print({f(s[1])})")
    return out

# ---------------------------------------------------------------- making them
EDGES = sorted({s * v + d for k in (0, 1, 3, 7, 8, 15, 16, 31, 32, 33, 47, 52, 53, 54, 62, 63) for v in [2 ** k] for s in (1, -1) for d in (-2, -1, 0, 1, 2) if -2 ** 63 <= s * v + d < 2 ** 63})
FLOATS = [0.0, -0.0, 0.5, -0.5, 1.5, 2.5, -2.5, 1.0, -1.0, 3.0, 0.1, 1e-3, 7.25, 1e15, 2.0 ** 52 + 0.5, 2.0 ** 53, -2.0 ** 53, 2.0 ** 53 + 2, 2.0 ** 62, 2.0 ** 63, -2.0 ** 63, 2.0 ** 63 - 1024, -2.0 ** 63 - 2048, 2.0 ** 64, 1e19, 1e300, -1e300, 5e-324, -5e-324, 2.2250738585072014e-308,
          float("inf"), float("-inf"), float("nan"), 255.5, 256.0, -0.75, 65535.5, 2147483647.5, 2147483648.0, -2147483648.5, 4294967295.5]
class Maker:
    def __init__(self, seed): self.r = random.Random(seed); self.n = 0; self.calm = False
    def number(self, k):
        r = self.r; lo, hi = KIND[k]; w = r.random()
        if self.calm and r.random() < .9: return r.randrange(-9 if lo else 0, 21)
        if w < .55: v = r.randrange(-9, 21)
        elif w < .75: v = r.choice([lo, hi, lo + 1, hi - 1, hi // 2, hi // 2 + 1, lo // 2, 0, 1, -1])
        elif w < .9: v = r.choice(EDGES)
        else: v = r.randrange(lo, hi + 1)
        return v if lo <= v <= hi else r.choice([lo, hi, hi // 3, 0, 1])
    def real(self): return self.r.choice(FLOATS) if self.r.random() < (.1 if self.calm else .5) else self.r.choice([self.r.randrange(-50, 50) / 4, self.r.uniform(-1000, 1000), self.r.randrange(-9, 9) * 1.0])
    def value(self, t): return self.real() if t == "float" else self.r.random() < .5 if t == "bool" else self.number(t)
    def leaf(self, t, fixed=False):
        r = self.r; v = [n for n, k in self.vars.items() if k == t]; w = r.random()
        if v and (w < .7 or fixed): return ["var", t, r.choice(v)]
        l = [n for n, k in self.lists.items() if k == t]
        if l and w < .88: n = r.choice(l); return ["at", t, n, self.place(n)]
        return ["lit", t, self.value(t)] if not fixed else ["conv", t, ["lit", t, self.value(t)]] if t != "int" else ["var", "int", "a"]
    def place(self, l):             # an index; now and then outside
        r = self.r; w = r.random(); i = [n for n in self.counters if self.vars.get(n) == "int"]
        if i and w < (.25 if self.calm else .45): x = ["var", "int", r.choice(i)]; return x if r.random() < .5 else ["bin", "int", r.choice("+-"), x, ["lit", "int", r.randrange(1, 4)]]
        if w < (.35 if self.calm else .6): return ["lit", "int", r.randrange(-1, 2) if self.calm else r.randrange(-3, 4)]
        x = self.ex("int", 1) if r.random() < .7 else ["var", "int", r.choice(i or ["a"])]
        return ["bin", "int", "%", x, ["call", "int", "len", ["var", "list", l]]] if r.random() < .93 else x
    def ex(self, t, d):
        e = self.ex_(t, d)
        # what the compiler refuses: a constant that does not fit; `2 ** -1` is a float
        if e[0] == "conv" and e[2][0] in ("lit", "un") and t in KIND: return ["lit", t, self.number(t)]
        if e[0] == "bin" and e[2] == "**" and t == "int" and e[4][0] != "var" and not (e[4][0] == "lit" and e[4][2] >= 0): e[4] = ["var", "int", self.r.choice("abc")]
        return e
    def ex_(self, t, d):
        r = self.r; w = r.random()
        if d <= 0 or w < .12: return self.leaf(t)
        a = lambda k=t: self.ex(k, d - 1)
        if t == "bool":
            if w < .75: k = r.choice(["int", "int", "float", *SMALL]); return ["cmp", t, r.choice(["<", "<=", ">", ">=", "==", "!="]), a(k), a(r.choice(["int", "float"]) if k in ("int", "float") else k)]
            return ["logic", t, r.choice(["and", "or"]), a(), a()] if w < .93 else ["not", t, a()]
        if w < .2: return ["if", t, a("bool"), a(), a()]
        if t == "float":
            if w < .5: return ["bin", t, r.choice("+-*+-*/"), a(), a()]
            if w < .58: return ["bin", t, r.choice(["//", "%"]), a(), a()]
            if w < .66: return ["conv", t, a(r.choice(["int", "int", *SMALL]))]
            if w < .72: return ["bin", t, "/", a("int"), a("int")]
            if w < .78: return ["bin", t, "**", a(), ["lit", t, r.choice([2.0, 0.5, -1.0])]]
            if w < .84: return ["call", t, r.choice(["min", "max"]), a(), a()]
            if w < .88: return ["call", t, "abs", a()]
            if w < .91: return ["call", t, r.choice(["round"]), a(), ["lit", "int", r.randrange(-2, 5)]]
            if w < .94: return ["pair", t, "divmod", a(), a(), r.randrange(2)]
            l = [n for n, k in self.lists.items() if k == t]
            if l and w < .97: return ["part", t, "sum", r.choice(l), self.end(), self.end(), r.choice(["", "", "2", "-1", "-3"])]
            return ["un", t, "-", a()]
        if t == "int":
            if w < .48: return ["bin", t, r.choice("+-*+-*+-"), a(), a()]
            if w < .60: return ["bin", t, r.choice(["//", "%"]), a(), a()]
            if w < .66: return ["bin", t, r.choice("&|^"), a(), a()]
            if w < .72: return ["bin", t, r.choice(["<<", ">>", ">>"]), a(), self.count(64)]
            if w < .75: return ["bin", t, "**", a(), ["lit", t, r.randrange(0, 5)] if r.random() < .7 else a()]
            if w < .79: return ["bin", t, r.choice(["+%", "-%", "*%"]), a(), a()]
            if w < .84: return ["conv", t, a(r.choice(["float", *SMALL]))]
            if w < .87: return ["call", t, r.choice(["min", "max"]), a(), a()]
            if w < .90: return ["call", t, r.choice(["round", "math.floor", "math.ceil", "math.trunc"]), a("float")]
            if w < .92: return ["pair", t, "divmod", a(), a(), r.randrange(2)]
            if w < .94: k = r.choice(["i8", "i16", "u8", "u16"]); return ["bin", t, "<<", a(k), self.count(20)]
            l = [n for n, k in self.lists.items() if k == t]
            if l and w < .97: return ["part", t, r.choice(["sum", "len", "sum"]), r.choice(l), self.end(), self.end(), r.choice(["", "", "2", "-1", "-3"])]
            return ["un", t, r.choice("-~"), a()] if w < .985 else ["call", t, "abs", a()]
        bits = KIND[t][1].bit_length() + (KIND[t][0] < 0)
        if w < .45: return ["conv", t, ["bin", "int", "&", a("int"), ["lit", "int", KIND[t][1] >> r.randrange(0, 3)]] if t != "u64" and r.random() < (.95 if self.calm else .7) else a(r.choice(["int", "float", *[k for k in SMALL if k != t]]))]
        if w < .72: return ["bin", t, r.choice("+-*+-" if KIND[t][0] or not self.calm else "+*+++-"), a(), a()]
        if w < .80: return ["bin", t, r.choice(["//", "%"]), a(), a()]
        if w < .86: return ["bin", t, r.choice("&|^"), a(), a()]
        if w < .91: return ["bin", t, r.choice([">>", "<<"]) if bits > 16 else ">>", a(), self.count(bits)]
        if w < .97: return ["bin", t, r.choice(["+%", "-%", "*%"]), a(), a()]
        return ["un", t, "~" if KIND[t][0] == 0 or r.random() < .5 else "-", a()]
    def count(self, bits):          # of a shift: mostly possible, sometimes at the ends or outside
        r = self.r; w = r.random()
        if w < .6: return ["lit", "int", r.choice([0, 1, 2, 3, bits // 2, bits - 1])]
        if w < .9: return ["bin", "int", "&", self.ex("int", 1), ["lit", "int", bits - 1]] if bits & (bits - 1) == 0 else ["lit", "int", r.randrange(bits)]
        return ["lit", "int", r.choice([bits, bits + 1, 200])] if w < .95 and bits == 64 else self.leaf("int")
    def end(self):                  # of a slice: a text that is an expression in both languages
        r = self.r; return r.choice(["", "", "1", "-1", "3", "-3", "99", "-99", "a", "b", "-b", *(["c"] * 2), *[n for n in self.counters if self.vars.get(n) == "int"]])
    def block(self, depth, loop, size):
        r = self.r; b = []; known = dict(self.vars)
        for _ in range(size):
            w = r.random(); names = [n for n in self.vars if n not in self.counters]; v = r.choice(names); t = self.vars[v]
            if w < .24: b.append(["set", v, t, self.ex(t, r.randrange(1, 4))])
            elif w < .44:
                ops = ["+", "-", "*", "+", "-"] + ([] if t == "float" else ["&", "|", "^", "//", "%"]) + (["<<", ">>"] if t == "int" else []); op = r.choice(ops)
                if t != "bool": b.append(["aug", v, t, op, self.count(64) if op in ("<<", ">>") else self.ex(t, r.randrange(0, 3))])
            elif w < .56: l = r.choice(list(self.lists)); t = self.lists[l]; b.append(["put", l, t, self.place(l), self.ex(t, 2)] if r.random() < .6 else ["putaug", l, t, self.place(l), r.choice("+-*"), self.ex(t, 1)])
            elif w < .60: l = r.choice(list(self.lists)); b.append(["add", l, self.lists[l], self.ex(self.lists[l], 1)] if r.random() < .6 else ["pop", l, ["lit", "int", r.choice([0, -1, -1, 1])]])
            elif w < .62: l = r.choice(list(self.lists)); m = r.choice([m for m in self.lists if self.lists[m] == self.lists[l]]); b.append(["cut", l, self.lists[l], *[["lit", "int", r.randrange(-4, 5)] for _ in range(2)], m, *[["lit", "int", r.randrange(-4, 5)] for _ in range(2)]])
            elif w < .72 or depth == 0:
                if depth: b.append(["if", self.ex("bool", 2), self.block(depth - 1, loop, r.randrange(1, 3)), self.block(depth - 1, loop, 1) if r.random() < .4 else []])
                elif loop and r.random() < .25: b.append(["if", self.ex("bool", 1), [[r.choice(["break", "skip"])]], []])
            elif w < .76: b.append(["try", self.block(depth - 1, loop, r.randrange(1, 4)), self.block(0, False, 1) if r.random() < .5 else []])
            elif w < .80 and depth: self.n += 1; b.append(["while", f"n_{self.n}", self.ex("bool", 2), self.block(depth - 1, True, r.randrange(1, 4))])
            else: b.append(self.loop(depth))
            self.vars = {n: k for n, k in self.vars.items() if n in known}
        return b
    def loop(self, depth):
        r = self.r; self.n += 1; i, v = f"i_{self.n}", f"v_{self.n}"; w = r.random(); old = dict(self.vars); near = lambda: ["lit", "int", r.randrange(-3, 30)] if r.random() < .5 else ["bin", "int", "%", self.ex("int", 1), ["lit", "int", r.randrange(2, 40)]]
        size = r.randrange(1, 5)
        if w < .62:
            step = None if r.random() < .55 else ["lit", "int", r.choice([1, 2, 3, 5, -1, -2, -7])] if r.random() < .8 else ["bin", "int", "|", ["bin", "int", "%", ["var", "int", "b"], ["lit", "int", 5]], ["lit", "int", 1]]
            lo, hi = near(), near() if r.random() < .6 else ["call", "int", "len", ["var", "list", r.choice(list(self.lists))]]
            if step and step[0] == "lit" and step[2] < 0: lo, hi = hi, lo
            self.vars[i] = "int"; self.counters.append(i); s = ["for", i, lo, hi, step, self.block(depth - 1, True, size)]
        elif w < .85:
            l = r.choice(list(self.lists)); self.vars[v] = self.lists[l]; self.counters.append(v); s = ["each", v, l, self.block(depth - 1, True, size)]
        else:
            l = r.choice(list(self.lists)); self.vars[i] = "int"; self.vars[v] = self.lists[l]; self.counters += [i, v]; s = ["both", i, v, l, self.block(depth - 1, True, size)]
        self.vars = old
        return s
    def function(self, name):
        r = self.r; self.vars = {"a": "int", "b": "int", "c": "int", "x": "float", "y": "float"}; self.counters = []; self.lists = {"xs": "int", "fs": "float"}; k, m = r.choice(SMALL), r.choice(SMALL)
        self.vars.update(p=k, q=k, g=m); self.lists.update(ks=k)
        if r.random() < .4: self.lists["ys"] = "int"
        params = {**{n: t for n, t in self.vars.items()}, **{n: f"list[{t}]" for n, t in self.lists.items()}}; self.vars["d"] = "int"; self.vars["z"] = "float"
        self.calm = r.random() < .7
        body = [["set", "d", "int", ["lit", "int", r.randrange(0, 5)]], ["set", "z", "float", ["lit", "float", 0.0]]] + self.block(3, False, r.randrange(3, 8))
        calls = []
        for _ in range(7):
            calm = r.random() < .6; one = lambda t: (r.randrange(1, 24) / 2 if t == "float" else r.randrange(1, 12)) if calm else self.value(t); size = r.choice([1, 2, 5, 9, 17, 40, 40] if self.calm else [0, 1, 2, 5, 9, 17, 40])
            calls.append([[one(t[5:-1]) for _ in range(size if n != "fs" or r.random() < .7 else 7)] if t[0] == "l" else one(t) for n, t in params.items()])
        return {"name": name, "params": params, "body": body, "calls": calls}
def program(seed, functions): m = Maker(seed); return [m.function(f"f{k}") for k in range(functions)]
def write(fs, f):
    out = [HEAD if f is python else "import math"]
    for x in fs:
        ps = ", ".join(f"{n}: {t}" if f is cypra else n for n, t in x["params"].items()); vs = [n for n, t in x["params"].items()] + ["d", "z"]
        out += [f"def {x['name']}({ps})" + (" -> str:" if f is cypra else ":"), *text(x["body"], 1, f), "    return " + ' + " " + '.join(f"str({show(v, x)})" for v in vs)]
        ls = [n for n, t in x["params"].items() if t[0] == "l"]
        for k, c in enumerate(x["calls"]):
            args = [f"[{', '.join(value(v, t[5:-1], f) for v in a)}]" if t[0] == "l" else value(a, t, f) for a, t in zip(c, x["params"].values())]
            names = [n if n in ls else a for n, a in zip(x["params"], args)]
            out.append(f"def {x['name']}_{k}():"); out += [f"    {n}: {t} = {a}" if f is cypra else f"    {n} = {a}" for n, t, a in zip(x["params"], x["params"].values(), args) if n in ls]
            out += [f"    try: print(\"{x['name']} {k}\", {x['name']}({', '.join(names)}))", f"    except (ArithmeticError, ValueError, IndexError) as e: print(\"{x['name']} {k}\", type(e).__name__, {', '.join(show(l, x) for l in ls)})"]
    out += [f"{x['name']}_{k}()" for x in fs for k in range(len(x["calls"]))]
    return "\n".join(out) + "\n"
def value(v, t, f): return f(["lit", t, v])
def show(n, x): return f"list({n})" if x["params"].get(n) == "list[u8]" else n      # a list of u8 prints as bytes

# ---------------------------------------------------------------- running them
class Runner:
    def __init__(self, exe, folder): self.exe = os.path.abspath(exe); self.d = folder; self.env = dict(os.environ, CYPRA_CACHE=os.path.join(folder, "cache"), NO_COLOR="1", CYPRA_THREADS="1"); self.n = 0; self.lock = threading.Lock()
    def file(self, s, ending):
        with self.lock: self.n += 1; p = os.path.join(self.d, f"t{self.n}{ending}")
        open(p, "w", encoding="utf-8", newline="\n").write(s); return p
    def want(self, fs):
        p = self.file(write(fs, python), ".py")
        try: r = subprocess.run([sys.executable, "-I", p], capture_output=True, text=True, timeout=60)
        except subprocess.TimeoutExpired: return None
        finally: os.remove(p)
        if r.returncode: raise RuntimeError("the text for CPython is wrong: " + r.stderr[-600:])
        return r.stdout
    def got(self, fs, mode):
        flags, env = MODES[mode] if mode in MODES else ([], {"CYPRA_OFF": mode[4:]}); p = self.file(write(fs, cypra), ".cyp")
        try: r = subprocess.run([self.exe, "run", *flags, p], capture_output=True, text=True, timeout=240, env=dict(self.env, **env), stdin=subprocess.DEVNULL, errors="replace"); return r.stdout + (f"exit {r.returncode}: " + "\n".join(l for l in r.stderr.split("\n") if "preparing the runtime" not in l)[-900:] if r.returncode else "")
        except subprocess.TimeoutExpired: return "it does not end"
        finally: os.remove(p)
def first(want, got):
    x, y = want.split("\n"), got.split("\n"); k = next((k for k, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y))); return k, (x + [""])[k], (y + [""])[k] if k < len(y) else ""
def smaller(e):                     # expressions of the same type inside of e, and simple ones
    t = e[1]; out = [x for x in e[2:] if isinstance(x, list) and x[1] == t]
    if e[0] not in ("lit", "var"): out += [["lit", t, v] for v in ([0.0, 1.0] if t == "float" else [True, False] if t == "bool" else [0, 1])] if t in KIND or t in ("float", "bool") else []
    return out
def variants(fs):                   # all programs that are one step smaller
    for k in range(len(fs)):
        if len(fs) > 1: yield fs[:k] + fs[k + 1:]
    for k, f in enumerate(fs):
        for c in range(len(f["calls"])):
            if len(f["calls"]) > 1: g = copy.deepcopy(fs); del g[k]["calls"][c]; yield g
        def walk(b, path):
            for i, s in enumerate(b):
                yield path + [i], None
                for j, x in enumerate(s):
                    if isinstance(x, list) and x and isinstance(x[0], list): yield path + [i], ("up", j); yield from walk(x, path + [i, j])
                    elif isinstance(x, list) and x: yield from exprs(x, path + [i, j])
        def exprs(e, path):
            for n in range(len(smaller(e))): yield path, ("ex", n)
            for j, x in enumerate(e):
                if j > 1 and isinstance(x, list): yield from exprs(x, path + [j])
        for path, how in list(walk(f["body"], [])):
            if how is None and path in ([0], [1]): continue
            g = copy.deepcopy(fs); at = g[k]["body"]
            for q in path[:-1]: at = at[q]
            if how is None: del at[path[-1]]
            elif how[0] == "up": at[path[-1]:path[-1] + 1] = at[path[-1]][how[1]]
            else: at[path[-1]] = smaller(at[path[-1]])[how[1]]
            yield g
        for c, call in enumerate(f["calls"]):
            for i, a in enumerate(call):
                for new in ([a[:len(a) // 2], a[1:], a[:-1], [0 * v for v in a]] if isinstance(a, list) and a else [0 * a] if not isinstance(a, list) and a == a and a and abs(a) != float("inf") else []):
                    if new != a: g = copy.deepcopy(fs); g[k]["calls"][c][i] = new; yield g
def shrink(run, fs, mode, tries=700, workers=6):
    def bad(g):
        try: w = run.want(g); return w is not None and "error:" not in (x := run.got(g, mode)) and x != w
        except RuntimeError: return False
    while tries > 0:
        with cf.ThreadPoolExecutor(workers) as ex:
            found = None; todo = variants(fs)
            while found is None and tries > 0:
                batch = [g for _, g in zip(range(workers), todo)]
                if not batch: return fs
                tries -= len(batch); found = next((g for g, b in zip(batch, ex.map(bad, batch)) if b), None)
        if found: fs = found
    return fs
def main():
    if os.name == "nt":             # only when nothing else wants the processor
        import ctypes; k = ctypes.windll.kernel32; k.GetCurrentProcess.restype = ctypes.c_void_p; k.SetPriorityClass(ctypes.c_void_p(k.GetCurrentProcess()), 0x40)
    else: os.nice(10)
    a = sys.argv[1:]
    def option(n, d): i = a.index(n) if n in a else -1; v = a[i + 1] if i >= 0 else d; a[i:i + 2] = [] if i >= 0 else a[i:i + 2]; return v
    jobs, modes, count, keep = int(option("-j", "4")), option("-m", ""), int(option("-f", "12")), option("-k", None)
    if len(a) != 3: sys.exit(__doc__)
    folder = tempfile.mkdtemp(prefix="random_numbers"); keep = keep or folder; os.makedirs(keep, exist_ok=True); run = Runner(a[0], folder); run.got(program(0, 1)[:0], "on"); others = [m for m in MODES if m != "on"]; faults = skipped = 0; start = time.time()
    def one(seed):
        fs = program(seed, count); want = run.want(fs)
        if want is None: return seed, None, None, None, None
        for m in modes.split(",") if modes else ["on", others[seed % len(others)], others[(seed // len(others)) % len(others)]]:
            got = run.got(fs, m)
            if got != want: return seed, fs, m, want, got
        return seed, None, None, want, None
    with cf.ThreadPoolExecutor(jobs) as ex:
        for seed, fs, m, want, got in ex.map(one, range(int(a[1]), int(a[2]))):
            if want is None: skipped += 1; continue
            if fs is None: continue
            faults += 1; k, x, y = first(want, got); print(f"seed {seed}, mode {m}: DIFFERENT\n  CPython: {x[:300]}\n  Cypra:    {y[:300]}", flush=True)
            name = x.split(" ")[0] if x[:1] == "f" else ""; part = [f for f in fs if f["name"] == name]
            if "error:" in got: p = os.path.join(keep, f"refused{seed}.cyp"); open(p, "w", newline="\n").write(write(fs, cypra)); print("  ", got[-700:], "\n  ", p, flush=True); continue
            if not part or run.want(part) == run.got(part, m): part = fs
            small = shrink(run, part, m); p = os.path.join(keep, f"seed{seed}_{m.replace(':', '_')}.cyp"); open(p, "w", newline="\n").write(write(small, cypra)); w = run.want(small); bad = [q for q in MODES if run.got(small, q) != w]
            print(f"  wrong with: {' '.join(bad)}\n  {p}\n" + "\n".join("    " + l for l in write(small, cypra).split("\n")) + f"\n  CPython: {w[:400]!r}\n  Cypra:    {run.got(small, m)[:400]!r}", flush=True)
    print(f"{int(a[2]) - int(a[1])} programs, {skipped} too slow for CPython, {faults} faults, {time.time() - start:.0f} s"); shutil.rmtree(os.path.join(folder, "cache"), ignore_errors=True); sys.exit(faults > 0)
if __name__ == "__main__": main()
