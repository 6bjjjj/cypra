"""Random programs with assignments of several names: swaps, tuples that are taken apart, tables of pairs, functions that return pairs, errors in the middle.
Every program is run by CPython and by Cypra; a single difference is an error of the compiler (cgen/pairs.rs, nest.rs, ranges.rs, exprs.rs).

usage: python tests/tools/random_pairs.py CYPRA FIRST_SEED END_SEED [FUNCTIONS] [--native]        needs CYPRA_STD; stops at the first difference and keeps that program"""
import random
from random_loops import main
HEAD = '''class P:
    def __init__(self, x: int, y: int):
        self.x = x
        self.y = y
    def plus(self, o): return P((self.x + o.x) % 97, (self.y - o.y) % 89)
    def both(self) -> tuple[int, int]: return self.x, self.y
    def scaled(self, k: int):
        x, y = self.x * k, self.y + k
        return P(y % 101, x % 103)
class Grid:
    def __init__(self, w: int, h: int):
        self.w, self.h = w, h
        self.cells = [(i * 7919 + w) % 251 for i in range(w * h)]
        self.look = [3, 1, 2, 0]
    def add(self, k: int) -> int:
        self.cells.append(k % 5)
        return len(self.cells) % 7
STEPS = [(1, 0), (0, 1), (-1, 0), (0, -1)]
TABLE = [(3, 5, 8), (1, 4, 2), (6, 0, 7)]
def halves(n: int): return n // 2, n - n // 2
def three(n: int): return n & 3, n >> 2 & 7, (n ^ 5) % 11
def turned(a: int, b: int): return b, a
def at(k: int, x: int, y: int):
    dx, dy = STEPS[k % 4]
    return x + dx, y + dy
def twist(p: tuple[int, int], k: int): return p[1] + k & 1023, p[0] - k & 511
def mixed(p: tuple[int, int], q: tuple[int, int]): return p[0] + q[1] & 1023, q[0] ^ p[1] & 255
def weight(p: tuple[int, int]) -> int: return p[0] * 3 + p[1] & 4095
def opened(p) -> tuple[int, int]:
    if isinstance(p, int): return p & 255, p >> 2 & 255
    else: return p[1] & 255, p[0] & 255
def small(n: int) -> int:
    a, b = n & 15, n >> 1 & 15
    a, b = b, a + 1
    return a * 16 + b
'''
def program(seed, functions=60):
    r = random.Random(seed); out = [HEAD]
    for f in range(functions):
        V = ["a", "b", "c", "d", "e"]
        def atom(): return r.choice(V * 3 + ["p[0]", "p[1]", "o.x", "o.y", "xs[0]", "xs[a % 5]", "g.cells[b % 6]", "g.look[c & 3]", "len(xs)", "g.w", str(r.randrange(-9, 60))])
        def ex(k=2):
            if k == 0 or r.random() < .3: return atom()
            o = r.choice(["+", "-", "*", "&", "|", "^", ">>", "%", "//"]); x, y = ex(k - 1), atom()
            return f"({x} {o} {r.randrange(1, 9)})" if o in (">>", "%", "//") else f"({x} {o} {y})"
        def m(k=2): return f"{ex(k)} % {r.choice([7, 10, 101, 1009])}"
        def names(n): return r.sample(V, n)
        def cond():
            if r.random() < .3: return r.choice(["{} % {} == 0", "{} % {} != 0", "not {} % {}", "0 == {} % {}"]).format(atom(), r.choice([f"({atom()} | 1)", f"({atom()} & 63 | 1)", str(r.randrange(2, 9))]))
            return f"{atom()} {r.choice(['<', '>', '==', '<='])} {atom()}"
        def pairs(p):
            w = r.random(); x, y, z = names(3)
            if w < .14: return [f"{p}{x}, {y} = {y}, {x}"]
            if w < .30: return [f"{p}{x}, {y} = {m()}, {m()}"]
            if w < .38: return [f"{p}{x}, {y}, {z} = {m()}, {m()}, {m(1)}"]
            if w < .43: return [f"{p}{x}, xs[{r.choice([x, y])} % 5] = {m()}, {m(1)}"]
            if w < .48: return [f"{p}xs[{x} % 5], {x} = {m()}, {m(1)}"]
            if w < .52: return [f"{p}xs[{x} % 5], xs[{y} % 5] = xs[{y} % 5], xs[{x} % 5]"]
            if w < .57: return [f"{p}({x}, {y}), {z} = ({m()}, {m(1)}), {m(1)}"]
            if w < .63: return [f"{p}{x}, {y} = {r.choice(['halves(' + ex(1) + ')', 'turned(' + x + ', ' + ex(1) + ')', 'at(' + z + ', ' + x + ', ' + y + ')', 'o.both()'])}"]
            if w < .67: return [f"{p}{x}, {y}, {z} = three({ex(1)})"]
            if r.random() < .25:            # tuples as arguments, and calls in calls
                def two(d=2): return r.choice(["p", f"({x}, {y})", f"({m(1)}, {z})"]) if d == 0 or r.random() < .3 else r.choice([f"twist({two(d - 1)}, {atom()} % 9)", f"mixed({two(d - 1)}, {two(d - 1)})", f"opened({two(d - 1)})", f"opened({x})", f"halves({x})"])
                return [f"{p}{r.choice([f'{x}, {y}', 'p', f'xs[{x} % 5], {y}'])} = {two()}", f"{p}{z} = weight({two(1)})"]
            if w < .73: return [f"{p}{x}, {y} = ({m()}, {m(1)}) if {cond()} else ({m(1)}, {y})"]
            if w < .79: return [f"{p}p = {r.choice(['(p[1], p[0])', '(' + m() + ', p[0])', 'halves(' + x + ')', '(' + x + ', ' + y + ') if ' + cond() + ' else (p[1], ' + z + ')'])}"]
            if w < .83: return [f"{p}o = {r.choice(['o.plus(P(' + x + ', ' + y + '))', 'o.scaled(' + x + ' % 50)', 'P(*halves(' + x + '))'])}"]
            if w < .87: return [f"{p}{x}, {y} = ({x} := {m(1)}) + 1, {x}"]
            if w < .91: return [f"{p}{x}, o = o.x, P({x} % 60, {y} % 60)"]
            if w < .95: return [f"{p}match {x} & 1, {y} % 3:", f"{p}    case 0, 0: {z} = 1", f"{p}    case u, 1: {z} = u + 5", f"{p}    case u, v: {z} = u * 7 + v"]
            return [f"{p}{x}, {y} = small({z}), g.add({x})"] if r.random() < .5 else [f"{p}{x}, {y} = g.cells[{z} % 9], len(g.cells)"]
        def block(depth, ind, loops):
            p = "    " * ind; L = []
            for _ in range(r.randrange(1, 4)):
                w = r.random(); v = r.choice(V)
                if w < .55 or depth == 0: L += pairs(p)
                elif w < .60: L.append(f"{p}total = (total * 3 + {ex()}) % 1000003")
                elif w < .66: L.append(f"{p}if {cond()}:"); L += block(depth - 1, ind + 1, loops)
                elif w < .70:
                    x, y = names(2)
                    L += [f"{p}try:", f"{p}    {x}, {y} = {m(1)}, xs[{ex(1)} % 8]", *pairs(p + "    "), f"{p}except IndexError: {r.choice(V)} = {x} + {y}"]
                elif loops < 3:
                    t = r.random(); i, j = names(2)
                    if r.random() < .12:           # counts divisors: sums.rs and divides.rs
                        n = r.choice(["a", "b * 7", "e & 255", "1 << 33"]); L += [f"{p}for {i} in range({r.randrange(1, 4)}, {r.choice(['30', 'g.w * 4', 'd % 50'])}):", f"{p}    if {j} % {i} == 0: total += {r.choice(['1', '3', i])}", f"{p}{r.choice(V)} = total % 101 + {n} % 7"]
                        continue
                    if t < .2: L.append(f"{p}for {i} in range({r.choice(['4', 'g.w', str(r.randrange(1, 8))])}):")
                    elif t < .35: L.append(f"{p}for {i}, {j} in {r.choice(['STEPS', '((1, 0), (0, 1), (-1, 0))', '[(a, 2), (b, 3)]', 'zip(xs, g.look)', 'enumerate(xs[:4])'])}:")
                    elif t < .42: L.append(f"{p}for u{ind}, ({i}, {j}, w{ind}) in enumerate(TABLE):")
                    elif t < .50: L.append(f"{p}for q{ind} in STEPS:"); L.append(f"{p}    {i}, {j} = {i} + q{ind}[0], {j} + q{ind}[1]")
                    elif t < .66:
                        x, y, s, k = f"x{ind}", f"y{ind}", f"s{ind}", f"k{ind}"; a, b = r.choice([("0", "0"), ("1", "2"), ("a % 3", "b % 3"), ("-1", "0")])
                        L += [f"{p}for {y} in range(g.h - {r.randrange(3)}):", f"{p}    for {x} in range(g.w - {r.randrange(3)}):",
                              f"{p}        {s}, {k} = g.cells[{y} * g.w + {x}], ({y} + {b}) * g.w + {x} + {a}", f"{p}        " + r.choice([f"g.cells[{k}] = {s} ^ 1", f"if 0 <= {k} < len(g.cells): g.cells[{k}] = {s} + 1 & 255", f"total = total * 3 + g.cells[{k}] & 65535"]) ]
                        continue
                    elif t < .74:
                        k = f"n{ind}"; L += [f"{p}{k} = 0", f"{p}while {i} and {k} < 6:", f"{p}    {i}, {j}, {k} = {j} % ({i} % 9 | 1), {i}, {k} + 1"]
                    else:
                        k = f"n{ind}"; L += [f"{p}{k} = 0", f"{p}while {k} < 4 and {cond()}:", f"{p}    {k}, total = {k} + 1, total ^ {k}"]
                    L += block(depth - 1, ind + 1, loops + 1)
                    L.append(f"{p}    total = (total * 5 + {ex()} + {i}) % 1000003")
                    if r.random() < .15: L.append(f"{p}    if total % 7 == 3: break")
                else: L += pairs(p)
            return L
        out.append(f"def f{f}(a: int, b: int, xs: list[int], g: Grid) -> int:\n    c, d, e, total = 3, 7, 11, 1\n    p, o = (a, b), P(b, 4)\n" + "\n".join(block(4, 1, 0))
                   + "\n    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + p[0] * 11 + p[1] + o.x * 13 + o.y + sum(g.cells)) % 1000003\n")
    out.append("def run(name: str, f, a: int, b: int):\n    xs, g = [a, b, 5, 8, 13], Grid(5 + a % 3, 4)\n    try: print(name, f(a, b, xs, g), xs, g.cells[:12])\n    except (ZeroDivisionError, IndexError, ValueError, OverflowError) as e: print(name, 'raises', xs, g.cells)")
    out += [f"for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f{f}', f{f}, a, b)" for f in range(functions)]
    return "\n".join(out) + "\n"
if __name__ == "__main__": main(program, __doc__)
