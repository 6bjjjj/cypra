"""Functions: defaults, arguments by name, *args and **kwargs, functions in functions that share and change variables, lambdas made in loops, functions as values, decorators, recursion."""
from engine import Gen, number
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w("from functools import reduce, partial\nlog: list[str] = []\ndef mark(x) -> int:\n    log.append(str(x))\n    return len(log)"); sigs = []
    def num(vs, d=2):
        if d <= 0 or r.random() < .3: return r.choice(vs + [str(r.randrange(10))])
        x = r.randrange(9)
        if x <= 3: return f"({num(vs, d - 1)} {r.choice('+-*')} {num(vs, d - 1)})"
        if x == 4: return f"({num(vs, d - 1)} % {r.randrange(2, 9)})"
        if x == 5: return f"({num(vs, d - 1)} if {num(vs, 0)} {r.choice(['<', '>', '=='])} {num(vs, 0)} else {num(vs, d - 1)})"
        if x == 6: return f"max({num(vs, d - 1)}, {num(vs, 0)})"
        if x == 7: return f"mark({num(vs, 0)})"
        return f"abs({num(vs, d - 1)})"
    # functions with all kinds of parameters
    for f in range(5):
        need = [f"a{i}" for i in range(r.randrange(0, 3))]; opt = [f"b{i}" for i in range(r.randrange(0, 3))]; star = r.random() < .4; only = [f"c{i}" for i in range(r.randrange(0, 3))] if star or r.random() < .3 else []; kw = r.random() < .35
        ps = [x + r.choice([": int", ""]) for x in need] + [f"{x}: int = {r.randrange(9)}" for x in opt] + (["*rest"] if star else ["*"] if only else []) + [f"{x}: int = {r.randrange(9)}" if r.random() < .6 else f"{x}: int" for x in only] + (["**more"] if kw else [])
        must = [p.split(":")[0] for p in ps if p.startswith("c") and "=" not in p]; g.w(f"def f{f}({', '.join(ps)}) -> int:"); g.ind = 1; vs = need + opt + only
        if star: g.w("t = sum(rest) + len(rest)"); vs = vs + ["t"]
        if kw: g.w("for k, x in more.items(): mark(k + str(x))")
        g.w(f"mark('f{f}')")
        if vs and r.random() < .5: v = r.choice(vs); g.w(f"{v} = {num(vs)}")
        g.w(f"return ({num(vs or ['1'], 3)}) % 10007"); g.ind = 0; sigs.append((f, need, opt, star, only, must, kw))
    def call(vs, d=1):
        f, need, opt, star, only, must, kw = r.choice(sigs); a = lambda: num(vs, 0) if d == 0 or r.random() < .7 else call(vs, d - 1); pos = [a() for _ in need]; named = []; k = r.randrange(len(opt) + 1); pos += [a() for _ in opt[:k]]
        if star and k == len(opt) and r.random() < .7: pos += r.choice([[a()], [a(), a()], ["*xs"], ["*(1, 2)"]])
        else: named += [f"{x}={a()}" for x in opt[k:] if r.random() < .4]
        if need and not star and len(pos) == len(need) and r.random() < .3: named = [f"{need[-1]}={pos.pop()}"] + named
        named += [f"{x}={a()}" for x in only if x in must or r.random() < .5]
        if kw and r.random() < .7: named += r.choice([["zeta=5"], [f"eta={a()}", "alpha=2"]])
        r.shuffle(named); named.sort(key=lambda x: x.startswith("**")); return f"f{f}({', '.join(pos + named)})"
    g.w("def apply(f, x: int) -> int: return f(x)\ndef twice(f):\n    def g(x: int) -> int: return f(f(x)) % 1009\n    return g\ndef named(text: str):\n    def d(f):\n        def g(x: int) -> int:\n            mark(text)\n            return f(x) + 1\n        return g\n    return d\ndef passes(*args, **kwargs) -> int: return len(args) * 10 + len(kwargs)")
    g.w(f"@named('deco')\ndef dec1(x: int) -> int: return {num(['x'])}\n@twice\n@named('inner')\ndef dec2(x: int) -> int: return {num(['x'], 1)}")
    g.w(f"def rec(n: int, k: int = 0) -> int:\n    if n <= 0: return k\n    return rec(n - {r.choice([1, 2])}, k * 2 + n) % 1009 + {r.choice(['0', 'rec(n - 3)', 'n'])}\ndef even(n: int) -> bool: return True if n == 0 else odd(n - 1)\ndef odd(n: int) -> bool: return False if n == 0 else even(n - 1)")
    for c in range(8):
        g.w(f"def case{c}(n: int, m: int):"); g.ind = 1; g.w("xs = [n, m, 3]"); vs = ["n", "m"]; fns = []; g.w("total = 0"); vs.append("total")
        for _ in range(r.randrange(6, 13)):
            k = r.randrange(17); x = g.new()
            if k <= 2: g.w(f"{x} = {call(vs)}"); vs.append(x); g.note(x, "log[-4:]")
            elif k == 3: # a closure that changes a variable of the function around it
                v = r.choice(vs); g.w(f"def {x}(k: int) -> int:"); g.w(f"    nonlocal {v}"); g.w(f"    {v} = ({num([v, 'k'])}) % 1009"); g.w(f"    return {v} + k"); fns.append(x); g.note(f"{x}(2)", v, f"{x}({v})", v)
            elif k == 4: # one that sees later changes
                v = r.choice(vs); g.w(f"def {x}(k: int, z: int = {num(vs, 1)}) -> int: return ({num([v, 'k', 'z'])}) % 1009"); fns.append(x); g.note(f"{x}(3)"); g.w(f"{v} = ({v} + 7) % 1009"); g.note(f"{x}(3)", f"{x}(1, z=2)", f"{x}(z=5, k=1)")
            elif k == 5: v = r.choice(vs); g.w(f"{x} = lambda k: ({num([v, 'k'])}) % 1009"); fns.append(x); g.note(f"{x}(n)", f"apply({x}, 5)")
            elif k == 6: # lambdas made in a loop: by reference, or bound as a default
                bind = r.random() < .5; g.w(f"{x} = []"); g.w(f"for i in range({r.randrange(1, 5)}):"); g.w(f"    {x}.append(lambda k{', i=i' if bind else ''}: k * 10 + i)"); g.note(f"[f(1) for f in {x}]"); g.note(f"[f(q) for q, f in enumerate([lambda k: k + n, lambda k: k * m])]")
            elif k == 7 and fns: f = r.choice(fns); g.note(f"apply({f}, 4)", f"twice({f})(1)", f"[{f}(q) for q in xs]", f"list(map({f}, xs))", f"sorted(xs, key={f})")
            elif k == 8: g.note(f"dec1({num(vs, 0)})", "dec2(n % 50)", "log[-3:]")
            elif k == 9: g.note(f"rec({r.randrange(12)})", f"even({r.randrange(9)})", "odd(n % 20)")
            elif k == 10: # a counter: state in a closure, two that share it
                g.w(f"def {x}(start: int):"); g.w("    c = start"); g.w("    def up(by: int = 1) -> int:"); g.w("        nonlocal c"); g.w("        c += by"); g.w("        return c"); g.w("    def get() -> int: return c * 2"); g.w("    return up, get"); g.w(f"u{x}, g{x} = {x}(n % 9)"); g.w(f"v{x}, h{x} = {x}(1)"); g.note(f"u{x}()", f"u{x}(5)", f"g{x}()", f"v{x}()", f"h{x}()", f"g{x}()")
            elif k == 11: g.note(f"reduce(lambda a, b: a * 2 + b, xs)", f"reduce(lambda a, b: a + b, xs, {r.randrange(9)})", "list(filter(lambda q: q > 2, xs))", f"(lambda a, b={num(vs, 0)}: a - b)(n)")
            elif k == 12: f = r.choice(fns + ["dec1"]); g.w(f"{x} = partial(max, {r.randrange(20)})" if False else f"{x} = {{'a': {f}, 'b': lambda k: k - 1}}"); g.note(f"{x}['a'](2)", f"{x}['b'](n)", f"[f(3) for f in {x}.values()]")
            elif k == 13: g.w("total = 0"); g.w(f"def {x}(k: int):"); g.w("    nonlocal total"); g.w("    if k > 0:"); g.w("        total += k"); g.w(f"        {x}(k - 1)"); g.w(f"{x}({r.randrange(8)})"); g.note("total")
            elif k == 14: g.note(f"passes({', '.join(num(vs, 0) for _ in range(r.randrange(4)))})", "passes(1, 2, a=1)", "passes(q=1, z=2)"); 
            elif k == 15: g.w(f"def {x}(*a: int) -> int:"); g.w("    a0 = a[0] if a else -1"); g.w("    return len(a) * 100 + a0"); g.note(f"{x}()", f"{x}(n)", f"{x}(*xs)", f"{x}(*[q for q in xs if q > 2])")
            else: v = r.choice(vs); g.w(f"{v} = ({call(vs)} + {num(vs)}) % 1009"); g.note(v, "len(log)")
        g.note(*vs); g.ind = 0
        for _ in range(2): g.w(f"try: case{c}({r.randrange(-5, 30)}, {r.randrange(9)})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__)')
    return g.text()
