"""Random programs from a grammar. A rule is a text with places like <int> or <str>: each place is filled with another rule of that name, or, when it gets too deep, with one of
the short rules (name0). `Gen.v` holds the variables of a type: they count as short rules. Every line that a program prints starts with a fixed label, so that a shorter program
still tells where the fault is."""
import random, re
PLACE = re.compile(r"<([a-z_]+[0-9]*)>")

class Gen:
    def __init__(g, seed, rules):
        g.r = random.Random(seed); g.rules = rules; g.out = []; g.ind = 0; g.v = {}; g.label = 0; g.count = 0; g.safe = False
    # ---- text
    def w(g, s):
        for l in s.split("\n"): g.out.append("    " * g.ind + l)
    def new(g, p="x"): g.count += 1; return f"{p}{g.count}"
    def note(g, *what): g.label += 1; g.w(f'print("#{g.label}", {", ".join(what)})')
    def chance(g, p): return g.r.random() < p
    def do(g, s):
        """A statement that may raise: in half of the cases (g.safe) the case goes on behind it. The others have no `try`, which would keep the compiler from much of what it does."""
        if not g.safe: g.w(s); return
        g.label += 1; g.w(f"try: {s}"); g.w(f'except Exception as e: print("#{g.label}", type(e).__name__)')
    # ---- expressions
    def e(g, sym, d=3):
        r = g.r; names = g.v.get(sym, []); short = g.rules.get(sym + "0", []); long = g.rules.get(sym, [])
        if d <= 0 or not long or r.random() < .15:
            if names and (not short or r.random() < .7): return r.choice(names)
            long = short or long
        t = r.choice(long); t = t(g) if callable(t) else t
        return PLACE.sub(lambda m: g.e(m[1], d - 1), t)
    def var(g, sym): return g.r.choice(g.v[sym])
    def text(g): return "\n".join(g.out) + "\n"

def pick(*xs): return lambda g: g.r.choice(xs)
def number(a, b): return lambda g: str(g.r.randrange(a, b))
