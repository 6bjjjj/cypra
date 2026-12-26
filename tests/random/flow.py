"""match with numbers, texts, sequences, mappings, classes, guards, alternatives and names; walrus; comprehensions with several loops and conditions, in one another; chained comparisons;
else of loops; conditional expressions; assignments to several names and with a star; unpacking in loops; global variables."""
from engine import Gen, number
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w("from dataclasses import dataclass\n@dataclass\nclass P:\n    x: int\n    y: int\n@dataclass\nclass Q:\n    p: P\n    name: str\n@dataclass\nclass R(P):\n    z: int = 5\ncounter = 0\ndef tick(n: int = 1) -> int:\n    global counter\n    counter += n\n    return counter")
    def num(vs, d=2):
        if d <= 0 or r.random() < .3: return r.choice(vs + [str(r.randrange(10))])
        x = r.randrange(9)
        if x <= 3: return f"({num(vs, d - 1)} {r.choice(['+', '-', '*', '%', '//', '^', '&', '|'])} {num(vs, d - 1)})" if x else f"({num(vs, d - 1)} {r.choice(['%', '//'])} {r.randrange(1, 7)})"
        if x == 4: return f"({num(vs, d - 1)} if {cond(vs, d - 1)} else {num(vs, d - 1)})"
        if x == 5: return f"-{num(vs, 0)}"
        if x == 6: return f"tick({num(vs, 0)})"
        return num(vs, 0)
    def cond(vs, d=2):
        x = r.randrange(9) if d > 0 else 0
        if x <= 2: return f"{num(vs, d - 1)} {r.choice(['<', '<=', '==', '!=', '>', '>='])} {num(vs, d - 1)}"
        if x == 3: return f"{num(vs, 0)} {r.choice(['<', '<='])} {num(vs, d - 1)} {r.choice(['<', '<=', '!='])} {num(vs, 0)}"
        if x == 4: return f"({cond(vs, d - 1)} {r.choice(['and', 'or'])} {cond(vs, d - 1)})"
        if x == 5: return f"not {cond(vs, 0)}"
        if x == 6: return f"{num(vs, 0)} in {r.choice(['(1, 2, 3)', '[0, 5]', '{4, 6}', 'range(3, 8)'])}"
        if x == 7: return f"{num(vs, 0)} == {num(vs, 0)} == {num(vs, 0)}"
        return f"tick() % 2 == {r.randrange(2)}"
    def guard(vs): return f" if {cond(vs, 1)}" if r.random() < .3 else ""
    def lit(): return str(r.choice([0, 1, 2, 3, -1, 7, 10]))
    def arms(subject, kind, vs):
        g.w(f"match {subject}:"); g.ind += 1; n = r.randrange(2, 6)
        for a in range(n):
            more = []
            if kind == "int": p = r.choice([lit, lit, lambda: " | ".join(dict.fromkeys(lit() for _ in range(3))), lambda: f"({lit()} | {int(lit()) + 20}) as m{g.label}"])(); more = [p.split(" as ")[1]] if " as " in p else []
            elif kind == "str": p = r.choice(['"a"', '"b" | "c"', '""', '"long text"', '"é"', '"key" | "a"'])
            elif kind == "list": p, more = r.choice([("[]", []), ("[a]", ["a"]), ("[a, b]", ["a", "b"]), ("[a, *rest]", ["a", "len(rest)"]), ("[*rest, a]", ["a", "len(rest)"]), (f"[{lit()}, a, *_]", ["a"]), ("[a, _, b]", ["a", "b"]), ("[_, *rest]", ["len(rest)", "sum(rest)"]), (f"[{lit()} | {lit()}, *_]", [])])
            elif kind == "tuple": p, more = r.choice([(f"({lit()}, a)", ["a"]), (f"(a, {lit()})", ["a"]), ("(a, b)", ["a", "b"]), (f"({lit()}, {lit()})", []), (f"({lit()} | {lit()}, a)", ["a"])])
            elif kind == "class": p, more = r.choice([("P(x=0, y=a)", ["a"]), (f"P(x={lit()}, y={lit()})", []), ("P(a, b)", ["a", "b"]), ("R(x=a, z=b)", ["a", "b"]), (f"P(y={lit()})", []), ("R()", []), ("P(x=a)", ["a"])])
            else: p, more = r.choice([("Q(p=P(x=a, y=1))", ["a"]), ('Q(name="n")', []), ("Q(P(a, b), s)", ["a", "b", "len(s)"]), ("Q(p=P(y=2) as c)", ["c.x"]), ('Q(name="a" | "b", p=c)', ["c.y"])])
            if a == n - 1 and r.random() < .8: p, more = "_", []
            gd = guard(vs + more) if p != "_" else ""
            # a case that cannot be reached because of earlier ones is an error in Cypra (FAULTS.md, class 4): patterns without a number get a condition
            if kind in ("list", "tuple", "class", "nested") and not gd and p != "_" and not any(ch.isdigit() for ch in p): gd = f" if {(more + ['n'])[0]} > {r.randrange(6)}"
            g.w(f"case {p}{gd}:"); g.ind += 1; g.note(f"'arm {a}'", *more); g.w(f"t = ({num(vs + more)}) % 1009" if r.random() < .8 else "t += 1"); g.ind -= 1
        g.ind -= 1; g.note("t")
    def comp(vs, d=2):
        loops = r.randrange(1, 4) if d else 1; names = []; s = ""
        for i in range(loops):
            v = f"q{d}{i}"; s += f" for {v} in " + r.choice([f"range({r.randrange(1, 5)})", "xs", f"range({num(vs + names, 0)} % 4)", f"[{num(vs + names, 0)}, {num(vs + names, 0)}]", "sorted(xs)" ] + ([f"{comp(vs + names, d - 1)}"] if d > 1 and r.random() < .5 else [])); names.append(v)
            if r.random() < .4: s += f" if {cond(vs + names, 1)}"
            if r.random() < .15: s += f" if {names[-1]} != 2"
        return f"[{num(vs + names, 1)}{s}]"
    for c in range(8):
        g.safe = c % 2 == 1; g.w(f"def case{c}(n: int, m: int, s: str, xs: list[int]):"); g.ind = 1; g.w("t = 0"); vs = ["n", "m", "t"]
        for _ in range(r.randrange(6, 11)):
            k = r.randrange(20); x = g.new()
            if k == 0: arms(r.choice(["n", "n % 4", "m - 1", "len(xs)"]), "int", vs)
            elif k == 1: arms(r.choice(["s", "s[:1]", "s.lower()"]), "str", vs)
            elif k == 2: arms(r.choice(["xs", "xs[:2]", "xs[1:]", "[n, m]"]), "list", vs)
            elif k == 3: arms(r.choice(["(n, m)", "(n % 3, len(xs))", "(m, t)"]), "tuple", vs)
            elif k == 4: arms(r.choice(["P(n % 3, m)", "R(m, n, 7)", "(P(0, 1) if n > 3 else R(1, 2))"]), "class", vs)
            elif k == 5: arms(r.choice(["Q(P(n, m % 3), s)", 'Q(P(1, 2), "a")']), "nested", vs)
            elif k <= 8: g.do(f"print('#{c}.{len(g.out)}', {comp(vs)[:]})")
            elif k == 9: g.do(f"print('#{c}.{len(g.out)}', {{q: {num(vs + ['q'], 1)} for q in xs if {cond(vs + ['q'], 1)}}}, sorted({{{num(vs + ['q'], 1)} for q in {comp(vs, 1)}}}), sum({num(vs + ['a', 'b'], 1)} for a in xs for b in range(a % 3)))")
            elif k == 10: g.do(f"if ({x} := {num(vs)}) > {num(vs, 0)}: print('#{c}.{len(g.out)}', {x}, {x} + 1)") if not g.safe else g.note(num(vs, 1))
            elif k == 11: g.w(f"{x} = 0"); g.w(f"while ({x} := {x} + {r.randrange(1, 4)}) < {r.randrange(3, 12)}:"); g.w(f"    if {cond(vs + [x], 1)}: {r.choice(['break', 'continue', 'pass'])}"); g.w(f"    t += {x}"); g.w("else: t = -t"); g.note("t", x)
            elif k == 12: g.w(f"for {x} in {r.choice(['xs', 'range(n % 5)', 'enumerate(xs)' if False else 'reversed(xs)'])}:"); g.w(f"    if {cond(vs + [x], 1)}: {r.choice(['break', 'continue'])}"); g.w(f"    t = (t * 3 + {x}) % 1009"); g.w("else:"); g.ind += 1; g.note("'else'", "t"); g.ind -= 1; g.note("t")
            elif k == 13: g.do(f"a{x}, b{x} = {num(vs, 1)}, {num(vs, 1)}"); g.w(f"n, m = m, n"); g.note("n, m")
            elif k == 14: g.do(f"t, *w{x} = xs"); g.w("t = t % 1009"); g.do(f"print('#{c}.{len(g.out)}', t, [q for q in ({r.choice(['xs[1:]', 'xs', '[*xs, n]'])})])")
            elif k == 15: g.w(f"for (a{x}, b{x}), c{x} in zip([(1, n), (m, 2)], 'xy'):"); g.ind += 1; g.note(f"a{x}", f"b{x}", f"c{x}"); g.w(f"t += a{x} * b{x}"); g.ind -= 1
            elif k == 16: g.note(f"[({x}, len({x})) for {x} in (s, s + 'z', '') if {x}]", f"[y for y in xs if (w := y * 2) > 3 and w != 8]")
            elif k == 17: g.do(f"t = ({num(vs, 3)}) % 1009"); g.note("t", "counter")
            elif k == 18: g.w(f"if {cond(vs)}:"); g.w("    t += 5"); g.w(f"elif {cond(vs, 1)}:"); g.w("    t -= 1"); g.w("else: t *= 2"); g.note("t", "counter")
            else: g.do(f"print('#{c}.{len(g.out)}', {cond(vs, 3)}, {cond(vs, 2)}, counter)")
        g.ind = 0
        for _ in range(3): g.w(f"try: case{c}({r.randrange(-3, 12)}, {r.randrange(5)}, {r.choice(['s1', 'a', 'key', '', 'long text', 'é'])!r}, {[r.randrange(10) for _ in range(r.randrange(5))]})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__)')
    return g.text()
