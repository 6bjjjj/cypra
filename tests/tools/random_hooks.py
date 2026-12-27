"""random_hooks.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER] [--stress 0,3000] [--cores] [--shrink]     code of the program that runs where nobody expects it, and changes what the statement is working on.

The compiler finds out what a program never does (this list never gets longer here, this field always has the same list, nobody else knows this list) and leaves tests and copies away. Each such
fact ends where code of the program runs in the middle of a statement: a generator beside a list in zip(), an __eq__ in `in`, a __repr__ in print(), an index with `:=`, the second argument
of enumerate(). These programs put such code everywhere. In many of them some objects belong to a subclass that has special methods of its own, while the lists and variables name the base class. A program has few kinds of changes, so that most facts hold and one of them is wrong. Python says what is right; a run with collections
all the time shows memory that was given back too early. --shrink makes a program that differs as short as it can. `--shrink FILE` does it for one program."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

HOOKS = ["eq", "lt", "repr", "add", "bool", "len", "item", "has", "gen", "next", "prop", "exit", "say"]
# field: type, first values, kinds of changes ({w} is the object, {n} a number that differs each time)
FIELDS = {
    "nums": ("list[int]", ["[5, 6, 7]", "[k * k % 11 for k in range(6)]", "[3]", "[k % 90 for k in range(2500)]", "[]"],
             ["{w}.nums.append({n})", "{w}.nums.clear()", "{w}.nums = [{n}, {n} + 1]", "{w}.nums = [k + {n} for k in range(3000)]", "if len({w}.nums) > 1: {w}.nums.pop()", "{w}.nums.insert(0, {n})", "if len({w}.nums) > 0: {w}.nums[0] = {n}",
              "if len({w}.nums) > 0: del {w}.nums[0]", "{w}.nums += [{n}, 1]", "{w}.nums.sort()", "{w}.nums.reverse()", "{w}.nums = {w}.nums[1:]", "{w}.nums = []"]),
    "cells": ("list[Cell]", ["[Cell(4), Cell(2), Cell(9)]", "[Cell(k * 5 % 7) for k in range(5)]", "[Cell(1)]", "[Cell(k) for k in range(700)]"],
              ["{w}.cells.append(Cell({n}))", "{w}.cells.clear()", "{w}.cells = [Cell({n}), Cell(2)]", "if len({w}.cells) > 1: {w}.cells.pop()", "if len({w}.cells) > 0: {w}.cells[0] = Cell({n})", "if len({w}.cells) > 0: {w}.cells[-1].v = {n}",
               "{w}.cells.insert(0, Cell({n}))", "{w}.cells = [Cell(k + {n}) for k in range(900)]", "{w}.cells.reverse()"]),
    "words": ("list[str]", ["['ab', 'c', 'def']", "[f'w{k}' for k in range(5)]", "['one']", "[str(k) * 3 for k in range(900)]"],
              ["{w}.words.append(f'n{{{n}}}')", "{w}.words.clear()", "{w}.words = [f'x{{{n}}}', 'y']", "if len({w}.words) > 1: {w}.words.pop()", "if len({w}.words) > 0: {w}.words[0] = f'z{{{n}}}' * 9", "{w}.words = [f'{{k}}-{{{n}}}' for k in range(800)]"]),
    "rows": ("list[list[int]]", ["[[1, 2], [3], []]", "[[k, k + 1, k * 2] for k in range(4)]", "[[k] * 40 for k in range(60)]"],
             ["{w}.rows.append([{n}])", "if len({w}.rows) > 0: {w}.rows[0].append({n})", "if len({w}.rows) > 0: {w}.rows[0] = [{n}, 8]", "{w}.rows.clear()", "if len({w}.rows) > 1: {w}.rows[1].clear()", "{w}.rows = [[{n}, 7], [6]]",
              "if len({w}.rows) > 1: {w}.rows.pop()", "{w}.rows = [[k, {n}] for k in range(300)]"]),
    "table": ("dict[int, int]", ["{1: 10, 2: 20, 3: 30}", "{k: k * k for k in range(7)}", "{}", "{k: k + 1 for k in range(400)}"],
              ["{w}.table[{n} + 100] = {n}", "{w}.table[1] = {n}", "{w}.table.pop(2, None)", "{w}.table.clear()", "{w}.table = {{1: {n}, 9: 9}}", "{w}.table = {{k: {n} for k in range(500)}}"]),
    "names": ("dict[str, Cell]", ["{'a': Cell(1), 'b': Cell(2)}", "{str(k): Cell(k) for k in range(6)}"], ["{w}.names[f'n{{{n}}}'] = Cell({n})", "{w}.names['a'] = Cell({n})", "{w}.names.pop('a', None)", "{w}.names = {{'a': Cell({n})}}", "{w}.names.clear()"]),
    "marks": ("set[int]", ["{1, 4, 6}", "{k * 3 for k in range(5)}"], ["{w}.marks.add({n})", "{w}.marks.discard(4)", "{w}.marks = {{{n}, 1}}", "{w}.marks.clear()"]),
    "text": ("str", ["'abcab'", "'x'", "'hello world'", "'0123456789' * 700"], ["{w}.text += 'q'", "{w}.text = f't{{{n}}}'", "{w}.text = f'{{{n}}}' * 900", "{w}.text = {w}.text[1:]", "{w}.text = ''"]),
    "best": ("Cell", ["Cell(3)"], ["{w}.best = Cell({n})", "{w}.best.v = {n}", "{w}.best.v += 1"]),
    "count": ("int", ["2"], ["{w}.count += 1", "{w}.count = {n} % 4"]),
    "pair": ("tuple[int, str]", ["(1, 'one')"], ["{w}.pair = ({n}, f'p{{{n}}}')"]),
}
SHOW = {"nums": "len(o.nums), o.nums[:5], sum(o.nums) % 9973", "cells": "len(o.cells), [c.v for c in o.cells[:5]], sum([c.v for c in o.cells]) % 9973", "words": "len(o.words), o.words[:4]", "rows": "len(o.rows), o.rows[:3], sum([len(x) for x in o.rows])",
        "table": "len(o.table), list(o.table.items())[:4]", "names": "len(o.names), [(k, c.v) for k, c in list(o.names.items())[:4]]", "marks": "sorted(o.marks)", "text": "len(o.text), o.text[:12]", "best": "o.best.v", "count": "o.count", "pair": "o.pair"}
FAILS = ["IndexError", "KeyError", "ValueError", "ZeroDivisionError", "RuntimeError", "AttributeError"]

class Writer:
    def __init__(self, seed):
        r = self.r = random.Random(f"hooks {seed}")
        self.fields = r.sample(list(FIELDS), r.randint(3, 6))
        if not {"nums", "cells"} & set(self.fields): self.fields.append(r.choice(["nums", "cells"]))
        self.hooks = {h for h in HOOKS if r.random() < r.choice([.15, .5, .9])} | {"h"}
        every = [c for f in self.fields for c in FIELDS[f][2]]
        self.plan = r.sample(every, min(len(every), r.choice([1, 1, 2, 2, 3, 5])))
        self.direct = r.choice([0, 0, .1, .3])      # how often a statement itself stores something in the object
        self.twins = r.random() < .45; self.big = r.random() < .3; self.late = r.random() < .12 and len(self.fields) > 3; self.serial = 0
    def has(self, *names): return [n for n in names if n in self.fields]
    def name(self, p):
        self.serial += 1; return f"{p}{self.serial}"
    # ---- expressions: every one may run code of the program
    def o(self): return self.r.choice(self.objects)
    def at(self, field):
        "the field itself, or a variable that was set to it at the start of the function"
        return self.r.choice([f"{self.o()}.{field}"] * 3 + [a for a, f in self.alias if f == field])
    def I(self, d):
        r = self.r
        if d <= 0: return r.choice([str(r.randint(0, 9)), "x", "y", "q"] + self.ints + self.ints)
        a = lambda: self.I(d - 1 - (r.random() < .4)); e = [lambda: f"h({a()})"] * 4 + [lambda: f"({a()} + {a()})", lambda: f"({a()} * {a()} % 97)", lambda: f"(q := {a()})", lambda: f"({a()} if {self.B(d - 1)} else {a()})", lambda: f"max({a()}, {a()})",
             lambda: f"{self.C(d - 1)}.v", lambda: f"len({self.S(d - 1)})", lambda: f"len({self.L(d - 1)})", lambda: f"sum({self.L(d - 1)}) % 101", lambda: self.I(0), lambda: f"ask({self.S(d - 1)}, {a()})"]
        if self.local: e += [lambda: f"put({a()})"] * 2 + [lambda: f"loc[{a()} % len(loc)]", lambda: "len(loc)", lambda: f"loc[{a()}]"]
        if self.has("nums"): e += [lambda: f"{self.at('nums')}[{a()}]", lambda: f"{self.at('nums')}[{a()} % len({self.at('nums')})]", lambda: f"{self.at('nums')}[-1]", lambda: f"{self.at('nums')}.count({a()})", lambda: f"{self.at('nums')}.index({a()})"]
        if self.has("nums"): e += [lambda: f"len({self.at('nums')})", lambda: f"min({self.at('nums')})", lambda: f"{self.at('nums')}.pop()" if r.random() < self.direct else self.I(0), lambda: f"len({self.o()}.bag)", lambda: f"{self.o()}.bag[{a()}]", lambda: f"{self.o()}.total"]
        if self.has("rows"): e += [lambda: f"{self.at('rows')}[{a()}][{a()}]", lambda: f"len({self.at('rows')}[{a()}])", lambda: f"sum([len(z) for z in {self.at('rows')}])"]
        if self.has("table"): e += [lambda: f"{self.at('table')}[{a()}]", lambda: f"{self.at('table')}.get({a()}, {a()})", lambda: f"len({self.at('table')})", lambda: f"sum({self.at('table')}.values()) % 101"]
        if self.has("cells"): e += [lambda: f"len({self.at('cells')})", lambda: f"{self.at('cells')}.index(Cell({a()}))", lambda: f"{self.at('cells')}.count(Cell({a()}))"]
        if self.has("text"): e += [lambda: f"ord({self.at('text')}[{a()}])", lambda: f"{self.at('text')}.find({self.S(d - 1)})", lambda: f"len({self.at('text')})"]
        if self.has("count"): e += [lambda: f"{self.o()}.count"] * 2
        if self.has("pair"): e += [lambda: f"{self.o()}.pair[0]"]
        if self.has("marks"): e += [lambda: f"len({self.at('marks')})"]
        return r.choice(e)()
    def S(self, d):
        r = self.r
        if d <= 0: return r.choice(["'a'", "'b'", "s", "str(x)"] + self.texts + self.texts)
        a = lambda: self.I(d - 1); t = lambda: self.S(d - 1)
        e = [lambda: f"say({a()})"] * 3 + [lambda: f"str({a()})", lambda: "f\"" + "-".join("{" + r.choice([self.I, self.I, self.S, self.C])(0 if r.random() < .5 else 1).replace('"', "'") + "}" for _ in range(r.randint(1, 3))) + "\"", lambda: f"({t()} + {t()})", lambda: f"{t()}[{a()}:{a()}]", lambda: f"{t()}.upper()", lambda: f"repr({self.C(d - 1)})"]
        if self.has("words"): e += [lambda: f"{self.at('words')}[{a()}]", lambda: f"'+'.join({self.at('words')}[:4])", lambda: f"{self.at('words')}[-1]"]
        if self.has("text"): e += [lambda: self.at("text"), lambda: f"{self.at('text')}[{a()}]", lambda: f"{self.at('text')}[{a()}:{a()}]"]
        if self.has("pair"): e += [lambda: f"{self.o()}.pair[1]"]
        return r.choice(e)()
    def B(self, d):
        r = self.r
        if d <= 0: return r.choice(["x > y", "q % 2 == 0", "x != 3", "s < 'c'"])
        a = lambda: self.I(d - 1); e = [lambda: f"{a()} {r.choice(['<', '>', '==', '!=', '<='])} {a()}", lambda: f"{a()} < {a()} < {a()}", lambda: f"({self.B(d - 1)} and {self.B(d - 1)})", lambda: f"({self.B(d - 1)} or {self.B(d - 1)})", lambda: f"not {self.B(d - 1)}",
             lambda: f"{self.S(d - 1)} in {self.S(d - 1)}", lambda: f"Cell({a()}) == Cell({a()})", lambda: f"{self.C(d - 1)} < {self.C(d - 1)}", lambda: f"bool({self.C(d - 1)})"]
        if self.has("nums"): e += [lambda: f"{a()} in {self.at('nums')}", lambda: f"{a()} in {self.o()}.bag", lambda: f"{self.at('nums')} == {self.L(d - 1)}"]
        if self.has("cells"): e += [lambda: f"Cell({a()}) in {self.at('cells')}", lambda: f"any({b}.v > {self.I(0)} for {b} in {self.at('cells')})" if (b := self.name("c")) else "", lambda: f"{self.at('cells')}[:3] == [Cell({a()}), Cell({a()})]"]
        if self.has("table"): e += [lambda: f"{a()} in {self.at('table')}"]
        if self.has("marks"): e += [lambda: f"{a()} in {self.at('marks')}"]
        return "(" + r.choice(e)() + ")"
    def C(self, d):
        r = self.r
        if d <= 0: return r.choice(["c", "Cell(x)", "Cell(5)"] + self.cells)
        a = lambda: self.I(d - 1); e = [lambda: f"Cell({a()})", lambda: "c", lambda: f"({self.C(d - 1)} + {self.C(d - 1)})"]
        if self.has("cells"): e += [lambda: f"{self.at('cells')}[{a()}]", lambda: f"{self.at('cells')}[{a()} % len({self.at('cells')})]", lambda: f"{self.at('cells')}[-1]", lambda: f"min({self.at('cells')}[:9])", lambda: f"max({self.at('cells')}[:9])", lambda: f"sorted({self.at('cells')}[:9], key=lambda z: z.v)[0]"]
        if self.has("best"): e += [lambda: f"{self.o()}.best"] * 2
        if self.has("names"): e += [lambda: f"{self.at('names')}['a']", lambda: f"{self.at('names')}[{self.S(d - 1)}]"]
        return r.choice(e)()
    def L(self, d):
        r = self.r
        if d <= 0: return r.choice(["[x, y]", "[1, 2, 3]", "xs", "[q]"])
        a = lambda: self.I(d - 1); e = [lambda: f"[{a()}, {a()}]", lambda: f"[{a()}, {a()}, {a()}]", lambda: f"({self.L(d - 1)} + {self.L(d - 1)})", lambda: f"list(gen({a()} % 5))", lambda: f"sorted({self.L(d - 1)})", lambda: f"{self.L(d - 1)}[{a()}:{a()}]", lambda: self.comprehension(d)] * 2
        if self.has("nums"): e += [lambda: self.at("nums")] * 2 + [lambda: f"{self.at('nums')}[{a()}:{a()}]", lambda: f"{self.at('nums')}[:]", lambda: f"list({self.at('nums')})"]
        if self.has("rows"): e += [lambda: f"{self.at('rows')}[{a()}]"]
        if self.has("table"): e += [lambda: f"list({self.at('table')})", lambda: f"[{k} + {v} for {k}, {v} in {self.at('table')}.items()]" if (k := self.name("k")) and (v := self.name("v")) else ""]
        if self.local: e += [lambda: "loc", lambda: "loc[:]"]
        return r.choice(e)()
    def comprehension(self, d):
        keep = self.scope(); head = self.head(d - 1)
        while ":=" in head: self.back(keep); keep = self.scope(); head = self.head(d - 1)       # Python does not allow it there
        t = f"[{self.I(d - 1)} {head}{f' if {self.B(d - 1)}' if self.r.random() < .3 else ''}]"; self.back(keep); return t
    def scope(self): return self.ints[:], self.texts[:], self.cells[:]
    def back(self, k): self.ints, self.texts, self.cells = k
    def source(self, d):
        "what a loop walks over, and the names of its values"
        r = self.r; a = lambda: self.I(d); n = lambda kind: self.name({"i": "i", "s": "t", "c": "c"}[kind]); one = lambda e, kind: (e, (m := n(kind)), [(m, kind)])
        e = [lambda: one(f"range({a()} % 7)", "i"), lambda: one(f"gen({a()} % 5)", "i"), lambda: one(self.L(d), "i"), lambda: one(f"Steps({a()} % 4)", "i"), lambda: one(f"{self.S(d)}[:6]", "s")]
        if self.has("nums"): e += [lambda: one(self.at("nums"), "i")] * 4 + [lambda: one(f"reversed({self.at('nums')})", "i"), lambda: one(f"{self.o()}.bag", "i"), lambda: one(f"{self.at('nums')}[{a()}:]", "i"), lambda: one(f"range(len({self.at('nums')}))", "i"), lambda: one(f"{self.at('nums')}[::-1]", "i")]
        if self.has("cells"): e += [lambda: one(self.at("cells"), "c")] * 3 + [lambda: one(f"reversed({self.at('cells')})", "c"), lambda: one(f"sorted({self.at('cells')}[:7], key=lambda z: z.v)", "c")]
        if self.has("words"): e += [lambda: one(self.at("words"), "s")] * 2 + [lambda: one(f"reversed({self.at('words')})", "s")]
        if self.has("rows"): e += [lambda: one(f"{self.at('rows')}[{a()}]", "i"), lambda: ((f"{self.at('rows')}"), (m := self.name("z")), [(f"len({m})", "i"), (f"sum({m})", "i")])]
        if self.has("text"): e += [lambda: one(self.at("text"), "s")]
        if self.has("table"):
            pair = lambda: (f"{self.at('table')}.items()", f"{(k := n('i'))}, {(v := n('i'))}", [(k, "i"), (v, "i")])
            e += [lambda: one(self.at("table"), "i"), lambda: one(f"{self.at('table')}.values()", "i"), pair]
        if self.has("names"): e += [lambda: one(f"{self.at('names')}.values()", "c"), lambda: one(self.at("names"), "s")]
        if self.has("marks"): e += [lambda: one(f"sorted({self.at('marks')})", "i")]
        if self.local: e += [lambda: one("loc", "i")] * 2
        return r.choice(e)()
    def head(self, d):
        r = self.r; k = r.random(); src, target, names = self.source(d); known = list(names)
        if k < .3:
            more = [self.source(d) for _ in range(r.choice([1, 1, 2]))]; parts = [(target, src)] + [(t, e) for e, t, _ in more]; r.shuffle(parts); known += [x for m in more for x in m[2]]
            t = f"for {', '.join(f'({t})' if ',' in t else t for t, _ in parts)} in zip({', '.join(e for _, e in parts)})"
        elif k < .5:
            i = self.name("i"); known.append((i, "i")); t = f"for {i}, {f'({target})' if ',' in target else target} in enumerate({src}{r.choice(['', '', f', {self.I(d)}'])})"
        else: t = f"for {target} in {src}"
        for m, kind in known: {"i": self.ints, "s": self.texts, "c": self.cells}[kind].append(m)
        return t
    # ---- statements
    def store(self, d):
        r = self.r; a = lambda: self.I(d); e = []
        if self.has("nums"): n = lambda: self.at("nums"); e += [lambda: f"{n()}[{a()}] = {a()}", lambda: f"{n()}[{a()}] += {a()}", lambda: f"if len({(m := n())}) < 40: {m}.append({a()})", lambda: f"{n()}[{a()}], {n()}[{a()}] = {a()}, {a()}", lambda: f"del {n()}[{a()}]", lambda: f"{self.o()}.nums = {self.L(d)}[:50]", lambda: f"{n()}[{a()}:{a()}] = {self.L(d)}[:9]", lambda: f"{n()}.remove({a()})", lambda: f"{n()}.insert({a()}, {a()})"]
        if self.has("cells"): n2 = lambda: self.at("cells"); e += [lambda: f"{n2()}[{a()}] = {self.C(d)}", lambda: f"{n2()}[{a()}].v = {a()}", lambda: f"{n2()}[{a()}].v += {a()}", lambda: f"if len({(m := n2())}) < 40: {m}.append({self.C(d)})", lambda: f"{n2()}.remove(Cell({a()}))", lambda: f"{n2()}[{a()}], {n2()}[{a()}] = {self.C(d)}, {self.C(d)}"]
        if self.has("table"): e += [lambda: f"{self.at('table')}[{a()}] = {a()}", lambda: f"{self.at('table')}[{a()}] += {a()}", lambda: f"del {self.at('table')}[{a()}]"]
        if self.has("rows"): e += [lambda: f"{self.at('rows')}[{a()}][{a()}] = {a()}", lambda: f"{self.at('rows')}[{a()}].append({a()})", lambda: f"{self.at('rows')}[{a()}] = {self.L(d)}[:9]"]
        if self.has("words"): e += [lambda: f"{self.at('words')}[{a()}] = {self.S(d)}[:30]"]
        if self.has("text"): e += [lambda: f"{self.o()}.text += {self.S(d)}[:9]", lambda: f"{self.o()}.text = {self.S(d)}[:900]"]
        if self.has("best"): e += [lambda: f"{self.o()}.best = {self.C(d)}", lambda: f"{self.o()}.best.v += {a()}"]
        if self.has("count"): e += [lambda: f"{self.o()}.count += {a()}", lambda: f"{self.o()}.count = {a()}"]
        if self.has("names"): e += [lambda: f"{self.at('names')}[{self.S(d)}[:9]] = {self.C(d)}"]
        if self.has("marks"): e += [lambda: f"{self.at('marks')}.add({a()})"]
        return r.choice(e)()
    def show(self, d):
        "print() with a few values; long ones are cut"
        r = self.r; v = []
        for _ in range(r.randint(1, 3)): v.append(r.choice([lambda: self.I(d), lambda: self.I(d), lambda: f"{self.S(d)}[:40]", lambda: self.C(d), lambda: f"{self.L(d)}[:9]", lambda: self.B(d), lambda: f"{self.at('cells')}[:4]" if self.has("cells") else self.C(d)])())
        return f"yield f\"{'|'.join('{' + x.replace(chr(34), chr(39)) + '}' for x in v)}\"" if self.gen and not any("f\"" in x or "'" in x for x in v) else f"print({', '.join(v)})"
    def block(self, n, d, deep):
        lines = []; keep = self.scope()
        for _ in range(n): lines += self.statement(d, deep)
        self.back(keep); return ["    " + x for x in lines]
    def statement(self, d, deep):
        r = self.r
        if r.random() < self.direct: return [self.store(d)]
        simple = [lambda: [f"x = {self.I(d)}"], lambda: [f"y += {self.I(d)}"], lambda: [f"x, y = {self.I(d)}, {self.I(d)}"], lambda: [f"s = {self.S(d)}[:50]"], lambda: [f"c = {self.C(d)}"], lambda: [f"xs = {self.L(d)}[:30]"], lambda: [f"if len(xs) < 60: xs.append({self.I(d)})"],
                  lambda: [f"xs[{self.I(d)}] = {self.I(d)}"], lambda: [f"xs[{self.I(d)}] += {self.I(d)}"], lambda: [f"y = xs[{self.I(d)}]"], lambda: [f"h({self.I(d)})"]] + [lambda: [self.show(d)]] * 6 + [lambda: [f"g = {self.L(d)}[:20]", f"print(len(g), g)"]]
        if self.local: simple += [lambda: [f"if len(loc) > {self.I(0)}: y = loc[{self.I(d)}]"], lambda: [f"loc[{self.I(d)}] = {self.I(d)}"]]
        if deep <= 0 or r.random() < .45: return r.choice(simple)()
        n = r.randint(1, 3); body = lambda k=n: self.block(k, d, deep - 1); k = r.random()
        if k < .55:
            keep = self.scope(); head = self.head(d); b = body(); self.back(keep)
            if r.random() < .2: b += [f"    if {self.B(1)}: {r.choice(['break', 'break', 'continue'])}"]
            if r.random() < .3: b = [f"    if y > 400: break"] + b
            return [head + ":"] + b + (["else:", "    print('all')"] if r.random() < .1 else [])
        if k < .65: i = self.name("j"); return [f"{i} = 0", f"while {i} < {r.choice([f'len({self.L(0)})', self.I(1), '3'])} and {i} < 12:"] + [f"    {i} += 1"] + body()
        if k < .8: return [f"if {self.B(d)}:"] + body() + (["else:"] + body(1) if r.random() < .5 else [])
        if k < .88: return ["with Guard():"] + body()
        if k < .94: return [f"match {self.I(d)} % 3:", f"    case 0 if {self.B(1)}:"] + ["    " + z for z in body(1)] + ["    case 1:"] + ["    " + z for z in body(1)] + ["    case _:"] + ["    " + z for z in body(1)]
        return ["try:"] + body() + ["finally:", f"    y = h({self.I(0)})"]
    def case(self, k):
        r = self.r; form = r.choice(["function", "function", "method", "two", "global"]); self.gen = r.random() < .2; self.local = r.random() < .35
        self.objects = {"function": ["a"], "method": ["self"], "two": ["a", "b"], "global": ["w"]}[form]; self.ints, self.texts, self.cells = [], [], []; self.alias = []
        head = {"function": "a: World", "method": "self", "two": "a: World, b: World", "global": ""}[form]
        out = [f"def f{k}({head}) -> {'Iterator[str]' if self.gen else 'None'}:", "    x = y = 1", "    q = 2", "    s = 'c'", "    c = Cell(7)", "    xs: list[int] = [3, 1, 2]"]
        for f in self.has("nums", "cells", "words", "table", "rows"):
            if r.random() < .2: n = f"n{f}"; out.append(f"    {n} = {self.o()}.{f}"); self.alias.append((n, f))
        if self.local:
            out += [f"    loc: list[int] = {r.choice(['[1, 2, 3]', '[]', '[k * 3 % 8 for k in range(6)]', '[k % 50 for k in range(2000)]'])}", "    def put(k: int) -> int:"]
            c = r.choice(["loc.append(k)", "loc.clear()", "loc.pop()", "loc = [k, k + 1]", "loc = [k] * 2100", "loc.insert(0, k)", "loc = loc[1:]"]); out += (["        nonlocal loc"] if c.startswith("loc =") else []) + [f"        if 0 < len(loc) + (k > 2) and tick() < 50: {c}", "        return len(loc) + k % 3"]
        depth = r.choice([1, 2, 2, 3])
        for _ in range(r.randint(2, 6)):
            b = self.block(1, depth, 2)
            if r.random() < .7:
                b = ["    try:"] + ["    " + z for z in b]
                for f in FAILS[:r.choice([6, 6, 3])]: b += [f"    except {f}: print('{f}')"]
            out += b
        out.append(f"    {'yield str(' if self.gen else 'print('}len(xs) + x + y + q)")
        call = {"function": f"f{k}(w)", "method": f"w.f{k}()", "two": f"f{k}(w, w)", "global": f"f{k}()"}[form]
        run = [f"print('== {k}')", "w = World()", "steps = 0", "try:"] + ([f"    for line in {call}:", "        print(line)", "        act(9)"] if self.gen else [f"    {call}"])
        for f in FAILS + ["Enough"]: run += [f"except {f}: print('stopped by {f}')"]
        return form == "method", out, run + ["show(w)"]
    def world(self, methods):
        r = self.r; first = {f: r.choice([v for v in FIELDS[f][1] if self.big or "00" not in v]) for f in self.fields}; sets = [f"        self.{f}: {FIELDS[f][0]} = {first[f]}" for f in self.fields]; act = lambda h, k: f"act({k})" if h in self.hooks else "tick()"; out = []
        out += ["class Cell:", "    def __init__(self, v: int) -> None:", "        self.v: int = v", "    def __eq__(self, o: object) -> bool:", f"        {act('eq', 1)}", "        return isinstance(o, Cell) and self.v == o.v",
                "    def __lt__(self, o: 'Cell') -> bool:", f"        {act('lt', 2)}", "        return self.v < o.v", "    def __repr__(self) -> str:", f"        {act('repr', 3)}", "        return f'c{self.v}'",
                "    def __add__(self, o: 'Cell') -> 'Cell':", f"        {act('add', 4)}", "        return Cell((self.v + o.v) % 100)", "    def __bool__(self) -> bool:", f"        {act('bool', 5)}", "        return self.v % 3 != 0"]
        if self.twins:
            own = {"eq": ["    def __eq__(self, o: object) -> bool:", f"        {act('eq', 21)}", "        return isinstance(o, Cell) and self.v % 3 == o.v % 3"], "lt": ["    def __lt__(self, o: 'Cell') -> bool:", f"        {act('lt', 22)}", "        return self.v > o.v"],
                   "repr": ["    def __repr__(self) -> str:", f"        {act('repr', 23)}", "        return f't{self.v}'"], "str": ["    def __str__(self) -> str:", f"        {act('repr', 24)}", "        return f'<{self.v}>'"],
                   "add": ["    def __add__(self, o: 'Cell') -> 'Cell':", f"        {act('add', 25)}", "        return Cell((self.v + o.v * 2) % 100)"], "bool": ["    def __bool__(self) -> bool:", f"        {act('bool', 26)}", "        return self.v % 2 == 0"]}
            out += ["class Twin(Cell):"] + [z for h in r.sample(list(own), r.randint(1, 4)) for z in own[h]]
        if self.has("nums"): out += ["class Bag:", "    def __init__(self, o: 'World') -> None:", "        self.o = o", "    def __len__(self) -> int:", f"        {act('len', 6)}", "        return len(self.o.nums)", "    def __getitem__(self, k: int) -> int:", f"        {act('item', 7)}", "        return self.o.nums[k]",
                "    def __contains__(self, k: int) -> bool:", f"        {act('has', 8)}", "        return k in self.o.nums", "    def __iter__(self) -> Iterator[int]:", "        for z in self.o.nums:", f"            {act('gen', 10)}", "            yield z"]
        late = self.late and not any("Cell" in FIELDS[f][0] for f in self.fields[:1])
        if late:
            half = len(sets) // 2; out += ["class Base:", "    def __init__(self) -> None:"] + sets[half:] + ["class World(Base):", "    def __init__(self) -> None:"] + sets[:half] + ["        super().__init__()"]
        else: out += ["class World:", "    def __init__(self) -> None:"] + sets
        if self.has("nums"): out += ["        self.bag: Bag = Bag(self)", "    @property", "    def total(self) -> int:", f"        {act('prop', 11)}", "        return len(self.nums) + 1"]
        for m in methods: out += ["    " + z for z in m]
        out += ["class Steps:", "    def __init__(self, n: int) -> None:", "        self.n = n", "    def __iter__(self) -> 'Steps':", "        return self", "    def __next__(self) -> int:", f"        {act('next', 12)}", "        if self.n <= 0: raise StopIteration", "        self.n -= 1", "        return self.n",
                "class Guard:", "    def __enter__(self) -> 'Guard':", f"        {act('exit', 13)}", "        return self", "    def __exit__(self, a, b, c) -> bool:", f"        {act('exit', 14)}", "        return False",
                "class Enough(Exception): pass", "steps = 0", "w = World()", "def tick() -> int:", "    global steps", "    steps += 1", "    if steps > 4000: raise Enough()", "    return steps",
                "def act(k: int) -> int:", "    n = tick()", f"    if n < 70 and (n + k) % {r.choice([1, 2, 3, 5])} == 0:"]
        out += [f"        {'el' if i else ''}if n % {len(self.plan)} == {i}:\n            {c.format(w='w', n='n')}" for i, c in enumerate(self.plan)]
        if r.random() < .12: out += [f"    if n == {r.randint(3, 40)}: raise ValueError('hook')"]
        out += ["    return n", "def h(k: int) -> int: return (act(k) * 7 + k) % 5", f"def say(k: int) -> str: return f's{{{act('say', 15)} % 4 + k}}'", "def ask(t: str, k: int) -> int: return len(t) + k % 3", "def gen(n: int) -> Iterator[int]:", "    for z in range(n):", f"        {act('gen', 16)}", "        yield z * 2",
                "def show(o: World) -> None:"] + [f"    print('{f}', {SHOW[f]})" for f in self.fields] + ["    print(steps)"]
        return out

def program(seed, cases=None):
    g = Writer(seed); functions, methods, runs = [], [], []
    for k in range(cases or g.r.choice([1, 2, 3, 4])):
        method, text, run = g.case(k); (methods if method else functions).append(text); runs += run
    lines = g.world(methods) + [z for f in functions for z in f] + runs
    if g.twins: lines = [z if z.endswith("c = Cell(7)") else re.sub(r"(?<![\w'])Cell\(", lambda m: "Twin(" if g.r.random() < .35 else m[0], z) for z in lines]
    return "\n".join(["from typing import Iterator"] + lines) + "\n"

class Judge:
    "runs a program in CPython and here, and says what differs"
    def __init__(self, cypra, folder, stress, cores): self.cypra, self.d, self.stress, self.cores = cypra, Path(folder), stress, cores
    def run(self, cmd, limit, **more):
        env = dict(os.environ, PYTHONUTF8="1", CYPRA_CACHE=str(self.d / "cache"), CYPRA_STRICT="1", **more)
        try: p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=limit, env=env, stdin=subprocess.DEVNULL); return p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired: return -99, "", "does not end"
    def ask(self, text, name):
        f = self.d / name; py = f.with_suffix(".py"); py.write_text(text, encoding="utf-8"); exe = str(f) + ".exe"
        try:
            want = self.run([sys.executable, str(py)], 20)
            if want[0]: return "cpython", want[2][-300:]
            b = self.run([self.cypra, "build"] + (["--cores"] if self.cores else []) + [str(py), "-o", exe], 900)
            if b[0]: return "refused", (b[1] + b[2])[-900:]
            for s in self.stress:
                got = self.run([exe], 120, **({"CY_GC_STRESS": s} if s != "0" else {}))
                if got[0] == -99 and s != "0": continue        # so many collections take too long for this program
                if got[0] or got[1] != want[1]:
                    w, g = want[1].splitlines(), got[1].splitlines(); i = next((i for i in range(max(len(w), len(g))) if w[i:i + 1] != g[i:i + 1]), 0); part = [x for x in w[:i + 1] if x.startswith("== ")]
                    return "differs", f"stress {s}, exit {got[0]}, case {part[-1][3:] if part else '?'}, line {i + 1}\n  python {str(w[i:i + 1])[:300]}\n  here   {str(g[i:i + 1])[:300]} {got[2][-160:]}"
            return "", ""
        finally:
            for x in (py, Path(exe)):
                try: x.unlink()
                except OSError: pass
    def shrink(self, text, name, log=lambda t: None):
        "takes lines and blocks away as long as the program still differs in the same way"
        what = self.ask(text, name)[0]; lines = text.splitlines(); size = max(1, len(lines) // 4); tries = 0
        def block(i):
            pad = len(lines[i]) - len(lines[i].lstrip()); j = i + 1
            while j < len(lines) and len(lines[j]) - len(lines[j].lstrip()) > pad: j += 1
            return j
        while True:
            done = False; i = len(lines) - 1
            while i >= 0 and tries < 900:
                for j in dict.fromkeys([block(i), min(len(lines), i + size)] if size > 1 else [block(i), i + 1]):
                    t = lines[:i] + lines[j:]; tries += 1
                    if self.ask("\n".join(t) + "\n", name)[0] == what: lines = t; done = True; log(f"{len(lines)} lines after {tries} tries"); break
                i = min(i, len(lines)) - 1
            if size > 1: size //= 2
            elif not done or tries >= 900: return "\n".join(lines) + "\n"

def main():
    a = sys.argv[1:]
    def option(name, default):
        if name not in a: return default
        i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep, stress = int(option("-j", 4)), option("--keep", None), option("--stress", "0,3000").split(","); cores = "--cores" in a; shrink = "--shrink" in a; a = [x for x in a if x not in ("--cores", "--shrink")]
    if len(a) < 2: sys.exit(__doc__)
    keep = Path(keep) if keep else None; count = {"": 0, "cpython": 0, "refused": 0, "differs": 0}
    if keep: keep.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rhook", ignore_cleanup_errors=True) as d:
        judge = Judge(str(Path(a[0]).resolve()), d, stress, cores)
        if not a[1].isdigit(): print(judge.shrink(Path(a[1]).read_text(encoding="utf-8"), "s", lambda t: print(t, file=sys.stderr, flush=True))); return
        def one(seed):
            t = program(seed); what, text = judge.ask(t, f"p{seed}")
            if what == "differs" and shrink: t = judge.shrink(t, f"p{seed}"); text = judge.ask(t, f"p{seed}")[1]
            return seed, t, what, text
        with cf.ThreadPoolExecutor(jobs) as pool:
            for f in cf.as_completed([pool.submit(one, s) for s in range(int(a[1]), int(a[1]) + int(a[2]))]):
                seed, t, what, text = f.result(); count[what] += 1
                if sum(count.values()) % 50 == 0: print(f"... {sum(count.values())} programs", flush=True)
                if what: print(f"{seed} {what}: {text}", flush=True)
                if what and keep: (keep / f"{what}_{seed}.py").write_text(t, encoding="utf-8")
    print(f"{sum(count.values())} programs: {count['']} the same as in Python, {count['differs']} differ, {count['refused']} refused, {count['cpython']} that CPython does not run"); sys.exit(count["differs"] + count["refused"] > 0)
if __name__ == "__main__": main()
