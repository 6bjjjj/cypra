"""Exceptions: try, except, else and finally with return, break, continue and raise in every combination, nested and in loops, handlers for classes and their parents, `raise from`, a bare
raise, own exceptions with fields, with blocks that swallow errors, errors in functions that are called, in generators and in comprehensions. Every step leaves a trace."""
from engine import Gen, number
HEAD = """class Bad(ValueError):
    def __init__(self, code: int, text: str):
        super().__init__(text)
        self.code = code
class Worse(Bad):
    pass
class Other(Exception):
    pass
log: list[str] = []
def step(s: str) -> int:
    log.append(s)
    return len(log)
def said(e) -> str:
    # the texts of Python's own errors are different on purpose
    t = type(e).__name__
    return t if t in ("IndexError", "ZeroDivisionError") else t + " " + str(e)
class Guard:
    def __init__(self, name: str, eats: bool):
        self.name = name
        self.eats = eats
    def __enter__(self):
        step("in " + self.name)
        return self
    def __exit__(self, t, value, trace) -> bool:
        step(f"out {self.name} {t is None}")
        return self.eats
def boom(k: int, n: int) -> int:
    if k == 0: raise ValueError(f"value {n}")
    if k == 1: raise KeyError("key")
    if k == 2: return [1, 2, 3][n + 3]
    if k == 3: return n // (n - n)
    if k == 4: raise Bad(n, "bad " + str(n))
    if k == 5: raise Worse(n + 1, "worse")
    if k == 6: raise Other("other")
    if k == 7: return {"a": 1}["b" * (n + 1)]
    if k == 8: return int("x" + str(n))
    if k == 9: raise IndexError()
    if k == 10: raise RuntimeError("run", n)
    if k == 11: assert n < 0, "assertion"
    if k == 12: raise ValueError("outer") from KeyError("inner")
    if k == 13: raise StopIteration()
    if k == 14: raise NotImplementedError("later")
    return n
def inner(k: int, n: int) -> int:
    try:
        return boom(k, n)
    except KeyError as e:
        step("inner " + str(e))
        raise
    finally:
        step("left inner")
def rows(k: int, n: int):
    try:
        for i in range(4):
            yield i
            if i == n: boom(k, i)
    finally:
        step("rows closed")
"""
NAMES = ["ValueError", "KeyError", "IndexError", "ZeroDivisionError", "LookupError", "ArithmeticError", "Bad", "Worse", "Other", "Exception", "RuntimeError", "AssertionError", "(ValueError, KeyError)", "(IndexError, Other, ZeroDivisionError)", "(Bad, LookupError)", "NotImplementedError", "StopIteration", "BaseException"]
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w(HEAD)
    g.loops = 0
    for c in range(9):
        void = c % 3 == 2; g.w(f"def case{c}(k: int, n: int) -> int:"); g.start = len(g.out); g.ind = 1; g.w("a, b, s = n, 0, 'start'")
        def say(): g.label += 1; g.w(f'step(f"#{g.label} {{a}} {{b}} {{s}}")')
        def simple(loop, final):
            x = r.randrange(17)
            if x <= 2: g.w(r.choice([f"a += {r.randrange(1, 5)}", "b = a * 2 - b", "s = s[-6:] + str(a % 10)", "a, b = b, a", f"b += step('tick')"]))
            elif x <= 4: say()
            elif x <= 7: g.w(r.choice([f"a = boom({r.choice(['k', '(k + n) % 16', '(a + b) % 16', str(r.randrange(16))])}, n % 4)", f"b = inner({r.choice(['k', '(k + 1) % 16', 'a % 16'])}, n)", "b = [3, 1, 2][a % 5]", f"b += 10 // (n % {r.randrange(1, 4)})", f"b = sum([boom({r.choice(['k', '15'])}, i) for i in range(3)])"]))
            elif x == 8: g.w(f"if {cond()}: raise {r.choice(['ValueError(s)', 'KeyError(s)', 'Bad(a, s)', 'Worse(b, s)', 'Other(str(a))', 'IndexError(s)', 'ZeroDivisionError'])}")
            elif x == 9 and not final: g.w(f"if {cond()}: return {r.choice(['a', 'b', '100 + a', 'step(s)', 'boom(k, n)', 'inner(k, 1)'])}")
            elif x == 10 and loop: g.w(f"if {cond()}: {r.choice(['break', 'continue'])}")
            elif x == 11: g.w(f"for {g.new('v')} in rows({r.choice(['k', '(k + 2) % 16'])}, {r.randrange(5)}):"); g.w(f"    a += {'v' + str(g.count)}"); g.w(f"    if a > {r.randrange(3, 30)}: break")
            else: say()
        def cond(): return r.choice(["a > b", "a % 2 == 0", "b < 5", "k == n", "k > 4", "n % 3 == 1", "a < 12", "len(s) > 6", "k % 3 == 0", f"k == {r.randrange(16)}"])
        def block(d, loop, final=False, k=None):
            for _ in range(k or r.randrange(1, 4)): stmt(d, loop, final)
        def body(d, loop, final=False): g.ind += 1; block(d + 1, loop, final); g.ind -= 1
        def stmt(d, loop, final):
            x = r.randrange(12) if d < 5 and len(g.out) - g.start < 90 else 99
            if x in (5, 6) and g.loops > 1: x = 0
            if x <= 4:
                g.w("try:"); body(d, loop, final); n = r.choice([0, 1, 1, 1, 2, 3])
                for h in range(n):
                    t = r.choice(NAMES); way = r.randrange(5)
                    if h == n - 1 and r.random() < .15: g.w("except:")
                    elif way <= 1: g.w(f"except {t}:")
                    else:
                        e = g.new("e"); g.w(f"except {t} as {e}:"); g.ind += 1; g.label += 1; g.w(f'step(f"#{g.label} {{said({e})}} {{isinstance({e}, Bad)}}")')
                        if t in ("Bad", "Worse"): g.w(f"b = {e}.code")
                        if t not in ("BaseException",) and r.random() < .2: g.w(f"if {cond()}: raise {r.choice(['Other(s)', 'ValueError(s)', 'Bad(a, s)'])} from {e}")
                        g.ind -= 1
                    body(d, loop, final)
                    if r.random() < .12: g.w("    " + ("raise" if r.random() < .5 else f"if {cond()}: raise"))
                if n and r.random() < .4: g.w("else:"); body(d, loop, final)
                if not n or r.random() < .5: g.w("finally:"); body(d, False, True)      # a break or return in here is not allowed, or warned of
            elif x == 5:
                v = g.new("i"); g.w(f"for {v} in range({r.randrange(1, 4)}):"); g.w(f"    a += {v}"); g.loops += 1; body(d, True, final); g.loops -= 1
                if r.random() < .3: g.w("else:"); body(d, loop, final)
            elif x == 6:
                v = g.new("j"); g.w(f"{v} = 0"); g.w(f"while {v} < {r.randrange(1, 5)}:"); g.w(f"    {v} += 1"); g.loops += 1; body(d, True, final); g.loops -= 1
                if r.random() < .2: g.w("else:"); body(d, loop, final)
            elif x == 7: g.w(f"if {cond()}:"); body(d, loop, final); g.w("else:") if r.random() < .5 else g.w("elif a > 40:"); body(d, loop, final)
            elif x == 8: n = r.choice([1, 1, 2]); g.w("with " + ", ".join(f'Guard("g{g.label}{i}", {r.choice(["False", "False", "True", "k % 2 == 0"])})' + (f" as w{g.label}{i}" if r.random() < .3 else "") for i in range(n)) + ":"); body(d, loop, final)
            else: simple(loop, final)
        block(1, False, k=r.randrange(2, 5)); say(); g.w("return a * 10 + b"); g.ind = 0
    g.w("def run(name: str, f, k: int, n: int):\n    log.clear()\n    try: r = str(f(k, n))\n    except Exception as e: r = said(e)\n    print(name, k, n, r)\n    for x in log: print(x)")
    g.w("for k in range(16):"); g.w(f"    for n in {r.sample(range(8), 3)}:")
    for c in range(9): g.w(f"        run('#case{c}', case{c}, k, n)")
    return g.text()
