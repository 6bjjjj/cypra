"""Generators: yield in loops, branches, try and with, `yield from`, generators that use generators, closed early or by an error, next() with and without a default, endless ones with
itertools, generator expressions that see later changes, enumerate, zip, map and filter over them, recursion, objects that iterate."""
import re
from engine import Gen, number
def body_of(out, n):
    i = next(i for i, x in enumerate(out) if x.startswith(f"def g{n}(")); j = next((j for j in range(i + 1, len(out)) if out[j] and not out[j].startswith(" ")), len(out)); return out[i:j]
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w("from itertools import islice, takewhile, dropwhile, chain, count, cycle, accumulate, zip_longest, groupby, product, permutations, combinations, repeat, starmap\nlog: list[str] = []\nshut: list[str] = []\ndef mark(x) -> int:\n    log.append(str(x))\n    return len(log)"); gens = []
    def num(vs, d=1): return r.choice(vs + [str(r.randrange(8))]) if d <= 0 or r.random() < .4 else f"({num(vs, d - 1)} {r.choice('+-*')} {num(vs, d - 1)})"
    for f in range(7):
        g.w(f"def g{f}(n: int, k: int = {r.randrange(4)}):"); g.ind = 1; g.w("a = n"); g.loops = 0
        def block(d, loop, fin=False):
            for _ in range(r.randrange(1, 4)): stmt(d, loop, fin)
        def stmt(d, loop, fin):
            x = r.randrange(16) if d < 4 else r.randrange(5)
            if x <= 2 and not fin: g.w(f"yield ({num(['a', 'k', 'n'])}) % 101")
            elif x == 3: g.w(r.choice(["a += 1", "a = a * 2 % 50", "k += 1", "mark(a)", f"mark('g{f}')"]))
            elif x == 4: g.w(f"if {num(['a', 'k'], 0)} > {r.randrange(9)}: " + (r.choice(["break", "continue", "return"]) if loop and not fin else "a -= 3" if fin else "return"))
            elif x <= 7 and g.loops < 2: i = g.new("i"); g.w(f"for {i} in {r.choice([f'range({r.randrange(5)})', 'range(k % 4)', '[3, 1, 2]', f'range(k % 3, 5, 2)'])}:"); g.ind += 1; g.w(f"a = (a + {i}) % 97"); g.loops += 1; block(d + 1, True, fin); g.loops -= 1; g.ind -= 1
            elif x == 8 and g.loops < 2: i = g.new("j"); g.w(f"{i} = 0"); g.w(f"while {i} < {r.randrange(1, 4)}:"); g.ind += 1; g.w(f"{i} += 1"); g.loops += 1; block(d + 1, True, fin); g.loops -= 1; g.ind -= 1
            elif x == 9: g.w(f"if {num(['a', 'k', 'n'], 0)} % 2 == 0:"); g.ind += 1; block(d + 1, loop, fin); g.ind -= 1; g.w("else:"); g.ind += 1; block(d + 1, loop, fin); g.ind -= 1
            elif x <= 11 and not fin:
                g.w("try:"); g.ind += 1; block(d + 1, loop); g.w(r.choice(["mark('in')", "a += 10 // (a % 3)", "yield 7 // (n % 2)", "a = [1, 2][a % 4]"])); g.ind -= 1
                if r.random() < .5: g.w("except (ZeroDivisionError, IndexError) as e:"); g.w("    mark(type(e).__name__)"); g.w("    yield -1"); g.w("finally:") if r.random() < .6 else g.w("finally:")
                else: g.w("finally:")
                g.w(f"    shut.append('fin{f}')")
            elif x == 12 and gens and not fin and g.loops < 2: g.w(f"yield from g{r.choice(gens)}(a % 5, {r.randrange(3)})")
            elif x == 13 and gens and not fin and g.loops < 2: i = g.new("v"); g.w(f"for {i} in g{r.choice(gens)}({r.randrange(4)}):"); g.w(f"    yield {i} + 1"); g.w(f"    if {i} > {r.randrange(4, 40)}: {'break' if r.random() < .7 else 'return'}")
            elif x == 14 and not fin: g.w(f"yield from {r.choice(['[a, k]', 'range(k % 3)', '(5, 6)', '[q * 2 for q in range(3)]'])}")
            else: g.w("mark(k)") if fin else g.w("yield a")
        block(1, False); g.w("yield a % 7"); g.ind = 0; gens.append(f)
    g.w("def tree(n: int):\n    if n > 0:\n        yield from tree(n - 1)\n        yield n\n        yield from tree(n - 2)\ndef forever(a: int):\n    try:\n        while True:\n            yield a\n            a = (a * 3 + 1) % 100\n    finally:\n        shut.append('end of forever')\ndef pairs(n: int):\n    for i in range(n): yield i, str(i)\nclass Ring:\n    def __init__(self, xs: list[int]): self.xs = xs\n    def __iter__(self):\n        for x in self.xs: yield x\nclass Down:\n    def __init__(self, n: int): self.n = n\n    def __iter__(self): return self\n    def __next__(self) -> int:\n        if self.n <= 0: raise StopIteration\n        self.n -= 1\n        return self.n")
    def src(d=2):
        x = r.randrange(16) if d > 0 else r.randrange(5)
        if x <= 2: return f"g{r.choice(gens)}({r.choice(['n', '2', '3', 'n % 5'])}{r.choice(['', ', 2', ', k=1'])})"
        if x == 3: return f"tree({r.randrange(5)})"
        if x == 4: return r.choice(["range(n % 6)", "[4, 1, 3]", "Ring([5, 6, 7])", "Down(4)", "iter([1, 2])"])
        if x == 5: return f"islice(forever({r.randrange(9)}), {r.randrange(6)})"
        if x == 6: return f"(q * 2 for q in {src(d - 1)})"
        if x == 7: return f"(q for q in {src(d - 1)} if q % 2 == {r.randrange(2)})"
        if x == 8: return f"takewhile(lambda q: q < {r.randrange(3, 60)}, {src(d - 1)})"
        if x == 9: return f"chain({src(d - 1)}, {src(d - 1)})"
        if x == 10: return f"map(lambda q: q + 1, {src(d - 1)})"
        if x == 11: return f"filter(lambda q: q != 3, {src(d - 1)})"
        if x == 12: return f"accumulate({src(d - 1)})"
        if x == 13: return f"(a + b for a in {src(0)} for b in range(2))"
        if x == 14: return f"dropwhile(lambda q: q < 3, {src(d - 1)})"
        return f"sorted({src(d - 1)})"
    for c in range(8):
        g.w(f"def case{c}(n: int):"); g.ind = 1; g.safe = c % 2 == 1
        for _ in range(r.randrange(6, 12)):
            k = r.randrange(19); x = g.new()
            if k <= 3: g.do(f"print('#{c}.{len(g.out)}', list({src()}), log[-5:])")
            elif k == 4: g.do(f"print('#{c}.{len(g.out)}', sum({src()}), max({src()}, default=0), any(q > 5 for q in {src()}), all(q < 90 for q in {src()}))")
            elif k == 5: g.w(f"{x} = g{r.choice(gens)}(n)"); [g.do(f"print('#{c}.{len(g.out)}', next({x}{r.choice([', -5', ', -5', '']) }))") for _ in range(r.randrange(1, 5))]; g.do(f"print('#{c}.{len(g.out)}', list({x}), log[-4:])")
            elif k == 6: g.w(f"{x} = 0"); g.w(f"for q in {src()}:"); g.w(f"    {x} += q"); g.w(f"    if {x} > {r.randrange(2, 60)}: {r.choice(['break', 'break', 'continue'])}"); g.w(f"else: {x} = -{x}"); g.note(x, "log[-4:]")
            elif k == 7: f7 = r.choice(gens); flat = not any(re.search(r"(in|from) g\d", q) for q in body_of(g.out, f7)); g.w("shut.clear()"); g.w(f"{x} = g{f7}(n, 2)"); g.do(f"print('#{c}.{len(g.out)}', next({x}, 0))"); g.w(f"{x}.close()"); g.note("log[-4:]", f"next({x}, -9)", *(["shut[-1:]"] if flat else [])) # when a generator inside of this one is closed differs between versions of CPython
            elif k == 8: g.do(f"print('#{c}.{len(g.out)}', [(i, q) for i, q in enumerate({src()}, 1)], list(zip({src()}, {src()})))")
            elif k == 9: g.do(f"print('#{c}.{len(g.out)}', dict(pairs({r.randrange(5)})), [s for i, s in pairs(4) if i % 2], list(zip_longest({src(1)}, [1, 2], fillvalue=0)))")
            elif k == 10: g.w(f"{x} = [1, 2, 3]"); g.w(f"y{x} = (q * n for q in {x})"); g.w(f"{x}.append(4)"); g.w("n += 1"); g.note(f"list(y{x})", f"list(y{x})")
            elif k == 11: g.do(f"print('#{c}.{len(g.out)}', [(k, list(v)) for k, v in groupby({src()}, key=lambda q: q % 3)])")
            elif k == 12: g.do(f"print('#{c}.{len(g.out)}', {r.choice(['list(product([1, 2], [3, 4]))', 'list(permutations([1, 2, 3], 2))', 'list(combinations(range(4), 2))', 'list(islice(count(n, 2), 3))', 'list(islice(cycle([1, 2, 3]), 7))', 'list(repeat(n, 3))', 'list(starmap(lambda a, b: a * b, [(2, 3), (n, 2)]))'])})")
            elif k == 13: g.w(f"{x} = forever(n % 9)"); g.do(f"print('#{c}.{len(g.out)}', [next({x}) for i in range(3)], [q for i, q in zip(range(2), {x})], next({x}))"); g.w("shut.clear()"); g.w(f"{x}.close()"); g.note("shut")
            elif k == 14: g.do(f"a{x}, *b{x} = {src(1)}"); g.note("log[-3:]")
            elif k >= 16: # kept as a value: runs when it is asked, once
                kind = r.randrange(6); one = kind < 3; g.do(f"{x} = " + [f"map(lambda q: q + n, {src(1)})", f"filter(lambda q: q % 3 != 1, {src(1)})", f"(q + n for q in {src(1)})", f"zip({src(1)}, {src(1)})", f"enumerate({src(1)}, n)", f"zip(range(n), {src(1)}, 'abcdefgh')"][kind])
                if g.safe: g.out[-1] += f"; {x} = " + ["iter([0])", "iter([0])", "iter([0])", "iter([(0, 0)])", "iter([(0, 0)])", "iter([(0, 0, '')])"][kind]
                g.note("log[-3:]"); g.w("n += 1")
                for _ in range(r.randrange(1, 4)): g.do(f"print('#{c}.{len(g.out)}', {r.choice([f'next({x})', f'list({x})[:9]', f'[q for q in {x}]', f'sum({x})' if one else f'len(list({x}))', f'list(islice({x}, 2))', f'list(zip({x}, range(3)))', f'any(q for q in {x})', f'max({x}, default=None)' if False else f'list({x})'])}, log[-4:])")
            else: g.do(f"print('#{c}.{len(g.out)}', {{q: q * 2 for q in {src(1)}}}, sorted({{q % 5 for q in {src(1)}}}), ' '.join(str(q) for q in {src(1)}))")
        g.ind = 0
        for _ in range(2): g.w(f"try: case{c}({r.randrange(9)})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__, log[-3:])')
    return g.text()
