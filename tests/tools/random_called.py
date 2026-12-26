"""random_called.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER] [--share 1,2,3,16]     loops on all cores (--cores) whose rounds call something that reads what the loop sets.

The rule that they prove: a function finds the variable of the program, never the copy that a core has of it for its round. Whatever a round calls (a function, one behind it, a lambda, a
method, __str__, a property, a function value out of a list, a generator made before the loop or in the round) sees the value that Python shows it: before the store of the round, behind
it, when only some rounds store, and when the header of the loop sets it. Every reader works before it looks. The runs are those of random_cores.py: shared out in several ways, and with the memory under stress."""
import random, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import random_cores

HEAD = '''def work(x: int) -> int:
    t = x
    for k in range(30): t = (t * 31 + k) % 1009
    return t
class Box:
    def __init__(self, v: int): self.v = v
    def show(self) -> str: return f"box {self.v}"
def call(f) -> str: return f"{work(2)} {f()}"
def again(f) -> str: return call(f) + "!"
'''
# type: first value, value of round i, how to show it, stores that change it in place
TYPES = {"int": ("0", "work({i}) + {i}", "{x}", ["{x} += work({i})", "{x} = {x} * 3 % 1000 + work({i})"]), "float": ("0.5", "work({i}) * 0.5", "{x}", ["{x} += work({i}) * 0.25"]),
         "str": ("'none'", "f'<{{{i}}} {{work({i})}}>'", "{x}", ["{x} = {x}[-20:] + str(work({i}))"]), "bool": ("False", "work({i}) % 2 == 0", "{x}", ["{x} = not {x}"]),
         "list": ("[0]", "[{i}, work({i})]", "{x}", ["{x}.append(work({i}))", "{x}[0] = work({i})", "{x} = {x}[-3:] + [work({i})]"]), "tuple": ("(0, 1)", "({i}, work({i}))", "{x}", []),
         "Box": ("Box(0)", "Box(work({i}))", "{x}.show()", ["{x}.v = work({i})", "{x}.v += {i}"])}
READS = {
    "direct": ("", "str({s})"), "function": ("def r{k}() -> str:\n    w = work(3)\n    return f'{{w}} {{{s}}}'", "r{k}()"),
    "function of the round": ("def r{k}(n: int) -> str:\n    w = work(n)\n    return f'{{w}} {{{s}}} {{n}}'", "r{k}(i)"),
    "function behind": ("def q{k}() -> str: return f'{{work(4)}} {{{s}}}'\ndef r{k}() -> str: return q{k}() + '.'", "r{k}()"), "lambda": ("", "call(lambda: str({s}))"), "lambda behind": ("", "again(lambda: str({s}))"),
    "method": ("class R{k}:\n    def __init__(self, n: int): self.n = n\n    def get(self) -> str: return f'{{work(self.n)}} {{{s}}}'\nm{k} = R{k}(3)", "m{k}.get()"),
    "new object": ("class R{k}:\n    def __init__(self, n: int):\n        self.n = work(n)\n        self.t = str({s})", "R{k}(i).t"),
    "shown": ("class R{k}:\n    def __init__(self, n: int): self.n = n\n    def __str__(self) -> str: return f'{{work(self.n)}} {{{s}}}'", "f'{{R{k}(i)}}'"),
    "property": ("class R{k}:\n    def __init__(self, n: int): self.n = n\n    @property\n    def p(self) -> str: return f'{{work(self.n)}} {{{s}}}'", "R{k}(i).p"),
    "values": ("def a{k}() -> str: return f'a {{work(5)}} {{{s}}}'\ndef b{k}() -> str: return f'b {{work(6)}} {{{s}}}'\nf{k} = [a{k}, b{k}]", "f{k}[i % 2]()"),
    "generator": ("def y{k}():\n    while True: yield f'{{work(7)}} {{{s}}}'\ng{k} = y{k}()", "next(g{k})"), "generator of the round": ("def y{k}(n: int):\n    for j in range(n): yield f'{{work(j)}} {{{s}}}'", "'|'.join(y{k}(2))"),
    "list": ("def r{k}(j: int) -> str: return f'{{work(j)}} {{{s}}}'", "str([r{k}(j) for j in range(2)])"),
}
def program(seed, cases=9):
    r = random.Random(f"called {seed}"); L = [HEAD]
    for k in range(cases):
        x = f"x{k}"; t = r.choice(list(TYPES)); first, value, show, more = TYPES[t]; f = lambda s, i="i": s.format(x=x, i=i, k=k, s=show.format(x=x))
        kinds = [r.choice(list(READS)) for _ in range(1 if r.random() < 0.7 else 2)]
        if len(kinds) == 2 and (READS[kinds[0]][0] and READS[kinds[1]][0]): kinds = kinds[:1]        # both would define r0 or R0
        L.append(f"{x} = {first}"); L += [f(READS[q][0]) for q in kinds if READS[q][0]]
        set_ = r.choice(["always"] * 4 + ["sometimes", "either", "inner loop", "in place", "in place", "a function", "pair", "walrus", "in try", "header", "header"]); n = r.choice([40, 64, 90])
        s = {"always": [f"{x} = {f(value)}"], "sometimes": [f"if i % {r.choice([2, 3, 7])} == 1: {x} = {f(value)}"], "either": [f"if work(i) % 2 == 0: {x} = {f(value)}", f"else: {x} = {f(value, '(i + 5)')}"],
             "inner loop": ["for j in range(3):", f"    {x} = {f(value, '(i + j)')}"], "in place": [f(r.choice(more or ["{x} = " + value]))], "a function": [f"s{k}(i)"], "pair": [f"{x}, z{k} = {f(value)}, work(i)"],
             "walrus": [f"if ({x} := {f(value)}) is not None: h = i"], "in try": ["try:", f"    {x} = {f(value)}", f"    if i % 11 == 3: raise ValueError('e')", "except ValueError: pass"], "header": []}[set_]
        head = r.choice([f"for i, {x} in enumerate([{f(value)} for i in range({n})]):", f"for i, {x} in zip(range({n}), [{f(value)} for i in range({n})]):", f"for {x}, i in [({f(value)}, i) for i in range({n})]:"]) if set_ == "header" else f"for i in range({n}):"
        if set_ == "a function": L += [f"def s{k}(n: int):", f"    global {x}", f"    {x} = {f(value, 'n')}"]
        if set_ == "walrus" and t != "Box" and r.random() < .5: s = [f"h = str({x} := {f(value)})"]
        read = f(READS[r.choice(kinds)][1]); place = r.choice(["behind", "behind", "behind", "before", "both", "only when"])
        use = lambda e, c=r.randrange(5): [f"print({k}, i, {e})"] if c == 0 else [f"out.append({e})"] if c == 1 else [f"t += len({e})"] if c == 2 else [f"row[i] = len({e})"] if c == 3 else [f"p = {e}", "out.append(p + str(work(i)))"]
        body = {"behind": s + use(read), "before": use(read) + s, "both": use(read) + s + use(f(READS[kinds[-1]][1])), "only when": s + [f"if work(i) % 3 != 1: " + use(read)[0]]}[place]
        if r.random() < .4: body = ["w = work(i) + work(i + 1)", "row[i] += w"] + body
        if r.random() < .15: body += [f"if i == {r.randrange(5, 60)} and work(i) >= 0: break"]
        loop = ["out: list[str] = []", f"row = [0] * {n}", "t = 0"] + [head] + ["    " + y for y in body] + [f"print({k}, len(out), out[-2:], t, sum(row), str({show.format(x=x)}))", f"print({k}, 'then', {f(READS[kinds[0]][1]).replace('(i)', '(1)').replace('i % 2', '1')})", f"print(sum([len(o) * (j + 1) for j, o in enumerate(out)]), [o for j, o in enumerate(out) if j % 9 == 4])"]
        if r.random() < .5: L += [f"def loop{k}():"] + [f"    global {x}"] + ["    " + y for y in loop] + [f"loop{k}()"]
        else: L += [y.replace("out", f"out{k}").replace("row", f"row{k}").replace("out" + str(k) + ": list", f"out{k}: list") if y else y for y in loop]
    return "\n".join(L) + "\n"

if __name__ == "__main__":
    random_cores.__doc__ = __doc__; random_cores.program = program; random_cores.main()
