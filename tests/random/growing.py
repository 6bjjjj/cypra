"""Lists that grow in a loop, and everything that can happen to them there: read, cleared, shortened, seen under another name, handed on, changed by a function, a closure or a method,
grown while they are looped over, left with break, return and exceptions; functions that fill a list and return it."""
from engine import Gen
HEAD = """from __future__ import annotations
class P:
    def __init__(self, a: int): self.a = a
    def __repr__(self) -> str: return f"P{self.a}"
class Bag:
    def __init__(self):
        self.xs: list[int] = []
        self.names: list[str] = []
    def put(self, n: int): self.xs.append(n)
    def all(self) -> list[int]: return self.xs
shared: list[int] = [1]
def more(xs: list[int], n: int) -> int:
    xs.append(n)
    return len(xs)
def cut(xs: list[int]) -> int:
    if len(xs) > 5: del xs[1:4]
    return len(xs)
def look(xs: list[int]) -> int: return xs[-1] + len(xs) if xs else -1
def grow_shared(n: int) -> int:
    shared.append(n)
    if len(shared) > 9: shared.clear()
    return len(shared)
def risky(n: int) -> int:
    if n % 5 == 3: raise ValueError("three")
    return n
"""
KINDS = {"int": ["i", "n", "i * 2", "n - i", "len(<L>)", "sum(<l>) % 997", "risky(i)", "look(<l>)", "grow_shared(i)", "(<l>[-1] if <l> else 7)", "more(<l>, i)", "cut(<l>)", "bag.xs[-1] if bag.xs else i", "bump()", "<l>[i % len(<l>)] + 1 if <l> else 0", "max(<l>, default=0)"],
         "str": ['str(i)', '"ab"', 'f"{i}:{n}"', '"x" * (i % 3)', '(<s>[-1] + "." if <s> else "-")[-9:]', 'str(len(<s>))'], "float": ["i / 4", "n * 0.5", "float(len(<L>))", "float(sum(<f>))", "(<f>[0] if <f> else 1.5)"], "tuple": ["(i, str(n))", "(len(<L>), \"t\")", "(<t>[-1][0] + 1, \"u\") if <t> else (0, \"\")"], "row": ["[i, n]", "<l>", "<l>[:3]", "<l>[::-1]", "[0] * (i % 4)", "list(<l>)", "[q + 1 for q in <l>]"], "obj": ["P(i)", "P(len(<L>))", "<o>[-1] if <o> else P(9)"], "opt": ["i if i % 2 else None", "None"]}
NAMES = {"a": "int", "b": "int", "s": "str", "f": "float", "t": "tuple", "r": "row", "o": "obj", "u": "opt"}
TYPES = {"int": "int", "str": "str", "float": "float", "tuple": "tuple[int, str]", "row": "list[int]", "obj": "P", "opt": "int | None"}
CONDS = ["i % 3 == 0", "len(<L>) > 6", "n > 4", "<l>", "not <l>", "i in <l>", "len(<l>) % 2", "bag.xs", "i == 2"]
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w(HEAD)
    import re
    def fill(t):
        pick = {"L": lambda: r.choice(names), "l": lambda: r.choice(["a", "b", "a", "bag.xs", "shared", "arg", "alias"]), "s": lambda: "s", "f": lambda: "f", "t": lambda: "t", "o": lambda: "o"}
        return re.sub(r"<([A-Za-z])>", lambda m: pick[m[1]](), t)
    def value(k): return fill(r.choice(KINDS[k]))
    names = list(NAMES)
    def stmt(d, loop):
        k = r.randrange(40); v = r.choice(names); l = fill("<l>")
        if k < 15: g.w(f"{v}.append({value(NAMES[v])})")
        elif k == 15: g.w(f"{l}.append({value('int')})")
        elif k == 16: g.w(r.choice([f"{v}.clear()", f"if len({v}) > 8: {v}.clear()", f"if {v}: {v}.pop()", f"if {v}: {v}.pop(0)", f"del {v}[2:]", f"{v}.extend({v}[:2])", f"{v} += {v}[:1]", f"{v}[:] = {v}[:7]", f"{v} = {v}[:6]", f"{v} = []", f"{v}.reverse()", f"{v}.insert(0, {value(NAMES[v])})", f"{v} = list({v})", f"{v} *= 1", f"{v} = {v} + {v}[:1]"]))
        elif k == 17: g.w(r.choice(["a.sort()", "b.sort(reverse=True)", "a = b", "b = a", "alias = a", "alias = b", "bag.xs = a", "a = bag.xs", "bag.put(i)", "a, b = b, a", "add(i)", "arg = a", "s.sort()", "for q in range(3): add(q)", "b = bag.all()", "r.append(a)", "if r: r[-1].append(i)", "if r: a = r[0]"]))
        elif k == 18: g.w(f"if {fill(r.choice(CONDS))}: {r.choice(['break', 'continue']) if loop else 'pass'}")
        elif k == 19: g.w(f"if {fill('len(<L>) > 12')}: return {r.choice(['a', 'b', 'alias', '[1]', 'a[:2]'])}")
        elif k in (20, 21, 22) and d < 3:
            g.w(f"if {fill(r.choice(CONDS))}:"); block(d + 1, loop)
            if g.chance(.5): g.w("else:"); block(d + 1, loop)
        elif k in (23, 24, 25, 26) and d < 3: a_loop(d + 1)
        elif k == 27 and d < 3:
            g.w("try:"); block(d + 1, loop); g.w(r.choice(["except ValueError: ", "except (IndexError, ValueError): ", "finally: "]) + f"{v}.append({value(NAMES[v]).replace('risky(i)', '1')})")
        elif k == 28: g.w(f"n = {value('int')} % 50")
        elif k == 29: g.w(f"a.append(n := {value('int')} % 9)")
        elif k == 30: g.w(f"{r.choice(['a', 'b'])} = [{value('int')} for q in {fill('<l>')}[:5]]")
        elif k == 31: g.w(f"[{r.choice(['a', 'b'])}.append(q) for q in range({r.randrange(4)})]")
        elif k == 32: g.w(f"if {l}: {l}[-1] = {value('int')}")
        elif k == 33: g.w(f"if {l}: {l}[0] += {value('int')} % 7")
        else: note()
    def note():
        x = r.sample(names, 2); g.note(*[f"len({q})" if g.chance(.5) else f"{q}[-3:]" for q in x], "n")
    def block(d, loop):
        g.ind += 1; start = len(g.out)
        for _ in range(r.randrange(1, 5)): stmt(d, loop)
        if len(g.out) == start: g.w("pass")
        g.ind -= 1
    def a_loop(d):
        l = fill("<l>"); v = r.choice(names); i = r.choice(["i", "i", "i", "j"]); k = r.randrange(12)
        if k <= 4: g.w(f"for {i} in range({r.choice(['n % 7', '5', '9', '17', '3, 8', '9, 0, -2', 'len(' + l + ') % 9'])}):")
        elif k == 5: g.w(f"for {i} in {l}[:9]:")
        elif k == 6: g.w(f"for {i} in {l}:"); g.w(f"    if len({l}) > 20: break")
        elif k == 7: g.w(f"for {i}, q in enumerate({v}[:8]):")
        elif k == 8: g.w(f"for {i}, q in zip(range(9), {l}[:7]):")
        elif k == 9: g.w("k = 0"); g.w(f"while k < {r.randrange(3, 14)}:"); g.w("    k += 1")
        elif k == 10: g.w(f"while len({r.choice(['a', 'b'])}) < {r.randrange(4, 24)} and k < 300:"); g.w("    k += 1")
        else: g.w(f"for {i} in reversed(range({r.randrange(2, 12)})):")
        block(d, True)
        if g.chance(.2): g.w("else:"); block(d, False)
    for c in range(6):
        g.w(f"def case{c}(n: int, arg: list[int], bag: Bag) -> list[int]:"); g.ind = 1
        g.w("i = j = k = 0")
        for v in names:
            if v not in "ab" or True: g.w(f"{v}: list[{TYPES[NAMES[v]]}] = []")
        g.w("alias = a")
        g.w("def add(x: int): a.append(x)" if g.chance(.3) else "def add(x: int): arg.append(x)"); g.w("def bump() -> int:\n    bag.xs.append(len(bag.xs))\n    return len(bag.xs) % 5")
        a_loop(1)
        for _ in range(r.randrange(1, 4)): (a_loop if g.chance(.6) else lambda d: stmt(d, False))(1)
        g.w("print(" + ", ".join(names) + ", arg, bag.xs, shared, alias, n)"); g.w(f"return {r.choice(['a', 'a', 'b', 'alias', 'bag.xs'])}"); g.ind = 0
        # a function that only fills and returns: its list gets the room that the last ones needed
        t = r.choice(["int", "str", "float", "tuple", "obj"]); g.w(f"def fill{c}(n: int) -> list[{TYPES[t]}]:\n    out: list[{TYPES[t]}] = []\n    for i in range(n):\n        {r.choice(['out.append', 'if i % 2: out.append', 'if i != 3: out.append', 'if i > 40: return out[:3]' + chr(10) + '        out.append'])}({ {'int': 'i * n', 'str': 'str(i)', 'float': 'i / 2', 'tuple': '(i, str(n))', 'obj': 'P(i)'}[t]})\n    {r.choice(['return out', 'if len(out) == 2: return []' + chr(10) + '    return out', 'other = out' + chr(10) + '    other.reverse()' + chr(10) + '    return out'])}")
        g.w(f"def run{c}():"); g.ind = 1; g.w("own: list[int] = [5]\nbag = Bag()")
        for n in r.sample(range(12), 3): g.w(f"try: print('#c{c}', case{c}({n}, {r.choice(['own', 'own', 'shared', 'bag.xs', '[]'])}, bag), own, bag.xs)"); g.w("except Exception as e: print(type(e).__name__, own, bag.xs, shared)")
        g.w(f"keep = [fill{c}(k) for k in [{', '.join(str(r.choice([0, 1, 2, 3, 5, 9, 17, 45, 60])) for _ in range(7))}]]"); g.w("if keep[0]: keep[0].append(keep[0][0])"); g.w("print([len(q) for q in keep], [q[-2:] for q in keep], keep[0][:4])"); g.w("shared.clear()\nshared.append(1)"); g.ind = 0; g.w(f"run{c}()")
    return g.text()
