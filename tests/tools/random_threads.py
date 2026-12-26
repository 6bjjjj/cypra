"""random_threads.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER]     random programs in which other code runs while one waits, compared with CPython.

The rule that they prove: while a program waits (a queue, a lock, an event, a condition, a barrier, an executor, join(), await, next(), a signal), others may change
everything that they can reach; whatever the compiler had in its hands before has to be looked at again afterwards.
An observer, in one of many forms (function, method, closure, generator, comprehension, code of a module, async function), walks over shared lists, dictionaries, objects, texts and
variables, and waits somewhere in it, directly or deep in a call. Each time another thread makes one change. The turns are handed over strictly, so there is one result.
One difference is wanted, and counted apart: when keys of a dictionary come and go during a loop over it and its size is the same again, CPython goes on in an order that its
documentation leaves open, and here the loop always raises RuntimeError("dictionary keys changed during iteration")."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''import asyncio, queue, threading, time
from concurrent.futures import ThreadPoolExecutor
class Part:
    def __init__(self, x: int):
        self.x = x
        self.more = [x, x + 1, x + 2]
class Box:
    def __init__(self):
        self.items = [3, 1, 4, 1, 5, 9, 2, 6]
        self.n = 7
        self.text = "shared text"
        self.table = {0: 5, 1: 6, 2: 7, 3: 8}
        self.grid = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
        self.part = Part(3)
        self.flags = {1, 2, 3}
    def pause(self): step()
    def total(self) -> int: return sum(self.items) + self.n
OBSERVER_METHODS
box = Box()
n = 7
xs = [2, 7, 1, 8, 2, 8, 1, 8]
words = ["one", "two", "three", "a word that is longer than fifteen bytes"]
table = {0: 1, 1: 3, 2: 5}
turns = [0]
def name(e: BaseException) -> str:
    s = type(e).__name__
    if s == "RuntimeError": return str(e)
    return "AttributeError" if s == "NoneError" else s
log = ""
def total(a: list[int]) -> int:
    t = 0
    for q in a: t += q
    return t
def deep(k: int):
    if k > 0: deep(k - 1)
    else: step()
def change():
    global n, box, xs, log
    k = turns[0]
    turns[0] += 1
CHANGES
'''
# how the turn is given to the other thread and back: definitions, code that starts it, code that ends it
MODES = {
    "queue": ('''ask: queue.Queue[int] = queue.Queue()
done: queue.Queue[int] = queue.Queue()
def other():
    while ask.get(): 
        change()
        done.put(1)
def step():
    ask.put(1)
    done.get()
''', "helper = threading.Thread(target=other)\nhelper.start()", "ask.put(0)\nhelper.join()"),
    "semaphore": ('''go, done = threading.Semaphore(0), threading.Semaphore(0)
over = [False]
def other():
    while True:
        go.acquire()
        if over[0]: return
        change()
        done.release()
def step():
    go.release()
    done.acquire()
''', "over[0] = False\nhelper = threading.Thread(target=other)\nhelper.start()", "over[0] = True\ngo.release()\nhelper.join()"),
    "event": ('''go, done = threading.Event(), threading.Event()
over = [False]
def other():
    while True:
        go.wait()
        go.clear()
        if over[0]: return
        change()
        done.set()
def step():
    go.set()
    done.wait()
    done.clear()
''', "over[0] = False\nhelper = threading.Thread(target=other)\nhelper.start()", "over[0] = True\ngo.set()\nhelper.join()"),
    "condition": ('''cond = threading.Condition()
turn = [0]
def other():
    while True:
        with cond:
            while turn[0] == 0: cond.wait()
            if turn[0] == 2: return
            change()
            turn[0] = 0
            cond.notify_all()
def step():
    with cond:
        turn[0] = 1
        cond.notify_all()
        while turn[0] == 1: cond.wait()
''', "turn[0] = 0\nhelper = threading.Thread(target=other)\nhelper.start()", "with cond:\n    turn[0] = 2\n    cond.notify_all()\nhelper.join()"),
    "barrier": ('''meet = threading.Barrier(2)
over = [False]
def other():
    while True:
        meet.wait()
        if over[0]: return
        change()
        meet.wait()
def step():
    meet.wait()
    meet.wait()
''', "over[0] = False\nhelper = threading.Thread(target=other)\nhelper.start()", "over[0] = True\nmeet.wait()\nhelper.join()"),
    "start and join": ('''def step():
    t = threading.Thread(target=change)
    t.start()
    t.join()
''', "", ""),
    "executor": ('''pool = ThreadPoolExecutor(2)
def step(): pool.submit(change).result()
''', "", ""),
    "sleep": ('''turn = [0]
def other():
    while turn[0] != 2:
        if turn[0] == 1:
            change()
            turn[0] = 0
        time.sleep(0)
def step():
    turn[0] = 1
    while turn[0] == 1: time.sleep(0)
''', "turn[0] = 0\nhelper = threading.Thread(target=other)\nhelper.start()", "turn[0] = 2\nhelper.join()"),
    "generator": ('''def changes():
    while True:
        change()
        yield 1
source = [changes()]
def step(): next(source[0])
''', "", ""),
    "signal": ('''import signal
def on(number, frame): change()
signal.signal(signal.SIGTERM, on)
def step(): signal.raise_signal(signal.SIGTERM)
''', "", ""),
    "asyncio": ('''ask: asyncio.Queue[int] = asyncio.Queue()
done: asyncio.Queue[int] = asyncio.Queue()
async def other():
    while await ask.get():
        change()
        await done.put(1)
async def step():
    await ask.put(1)
    await done.get()
''', "helper = asyncio.create_task(other())", "await ask.put(0)\nawait helper"),
    "tasks": ('''async def one(): change()
async def step(): await asyncio.create_task(one())
''', "", ""),
}
ASYNC = ("asyncio", "tasks")
I = lambda s: ["    " + x for x in s]

class Make:
    def __init__(self, r, mode): self.r, self.mode, self.k, self.co = r, mode, 0, mode in ASYNC
    def new(self, c): self.k += 1; return f"{c}{self.k}"
    def lists(self, v): return v["lists"]
    # ------------------------------------------------ what the other one does
    def change(self):
        r = self.r; L = r.choice(["box.items"] * 3 + ["xs"] * 2 + ["box.grid[0]", "box.part.more"]); a, b = r.randrange(-9, 60), r.randrange(6)
        return r.choice([
            lambda: [f"{L}.append({a})"], lambda: [f"for q in range({r.randrange(2, 40)}): {L}.append(q)"], lambda: [f"if {L}: {L}.pop()"], lambda: [f"if len({L}) > 3: del {L}[{r.randrange(3)}:{r.randrange(2, 4)}]"], lambda: [f"{L}.clear()"],
            lambda: [f"{L} = [{a}, {b}, {a + b}]"], lambda: [f"if {L}: {L}[{b} % len({L})] = {a}"], lambda: [f"{L}.insert(0, {a})"], lambda: [f"{L}.sort()"], lambda: [f"{L} += [{a}, {b}]"], lambda: [f"{L}.reverse()"],
            lambda: [f"n = {b + 2}"], lambda: ["n += 1"], lambda: [f"box.n = {b + 1}"], lambda: ["box.n += 2"], lambda: [f"box.n = {r.choice([0, 1, 3])}"], lambda: [f"box.text = {r.choice(['x', 'another text that is not short', 'ab'])!r} + str(k)"], lambda: [f"table[{b}] = {a}"], lambda: [f"table.pop({b}, 0)"],
            lambda: [f"box.table[{b}] = {a}"], lambda: [f"box.table.pop({b}, 0)"], lambda: ["box.table.clear()"], lambda: ["if box.grid: box.grid.pop()"], lambda: [f"box.grid.insert(0, [{a}])"], lambda: [f"box.part = Part({a})"], lambda: ["box.part.x += 5"],
            lambda: [f"log += '{a};'"], lambda: ["log = log[-9:]"], lambda: ["box.text += 'more'"], lambda: [f"words.append('w' * {b + 12})"], lambda: ["words.pop(0) if words else ''"], lambda: [f"words[-1:] = ['{b}', 'end']"], lambda: ["box.flags.add(k + 10)"], lambda: [f"box.flags.discard({b})"], lambda: ["box = Box()"], lambda: [f"xs = list(range({b + 3}))"],
        ])()
    # ------------------------------------------------ numbers and lists that the observer looks at
    def num(self, v, d=2):
        r = self.r; i = r.choice(v["ints"]); L = r.choice(self.lists(v)); a = lambda: self.num(v, d - 1)
        if d and r.random() < .1:       # others run in the middle of the expression
            h = f"await hold({a()})" if self.co else f"hold({a()})"
            return r.choice([f"({h})", f"({a()} + ({h}))", f"(({h}) - {a()})", f"({a()} * 2 + ({h}) + {a()})", f"[{a()}, {h}, {a()}][{r.randrange(3)}]", f"len(f'{{box.text}} {{{h}}} {{box.text}} {{{i}}}')", f"{L}[({h}) % 3]", f"({L}[0] + ({h}) + {L}[0])", f"(len({L}) - ({h}) + len({L}))"])
        flat = [lambda: i, lambda: str(r.randrange(1, 9)), lambda: f"{L}[{i}]", lambda: f"{L}[{i} % 4]", lambda: f"{L}[-1]", lambda: f"len({L})", lambda: "n", lambda: "box.n", lambda: "box.part.x", lambda: "len(box.text)", lambda: "len(words)", lambda: f"box.grid[{i} % 3][{r.randrange(3)}]", lambda: f"table.get({i}, -1)",
                lambda: f"box.table[{i} % 4]", lambda: f"ord(box.text[{i} % 5])", lambda: "box.total()", lambda: f"total({L})", lambda: f"len(words[{i} % 4])", lambda: f"int({i} in box.flags)", lambda: "len(table)"]
        if d == 0: return r.choice(flat)()
        return r.choice(flat * 2 + [lambda: f"({a()} % n)", lambda: f"({a()} % box.n)", lambda: f"({a()} // n)", lambda: f"({a()} // len({L}))", lambda: f"({a()} + {a()})", lambda: f"({a()} - {a()})", lambda: f"({a()} * {r.randrange(2, 5)} % 1009)", lambda: f"sum([q % n for q in {L}])",
            lambda: f"sum([q * 2 for q in {L} if q > {r.randrange(4)}])", lambda: f"max({L} or [0])", lambda: f"{L}.count({r.randrange(9)})", lambda: f"len([q for q in {L}[1:] if q % 2])", lambda: f"min({a()}, {a()})"])()
    def wait(self, inner=0):
        r = self.r
        if self.co: return r.choice(["await step()"] * 3 + ["await pause()", "await box.rest()"])
        return r.choice(["step()"] * 3 + ["deep(2)", "box.pause()", "(lambda: step())()"])
    def stmt(self, v, d, loop):
        r = self.r; L = r.choice(self.lists(v)); c = r.randrange(16 if d else 12)
        if c < 3: return [self.wait()]
        if c < 6: return [f"out.append({self.num(v)})"]
        if c < 8: return [f"t += {self.num(v)}"]
        if c == 8: x = self.new("v"); s = f"{x} = {self.num(v)}"; v["ints"].append(x); return [s]
        if c == 9: return [r.choice([f"if {L}: {L}[{r.choice(v['ints'])} % len({L})] = {self.num(v, 1)}", f"box.n = {self.num(v, 1)} % 5 + 1", f"table[{r.randrange(5)}] = {self.num(v, 1)}", f"seen += str({self.num(v, 1)}) + ','"])]
        if c == 11 and r.random() < .5:
            h = f"await hold({self.num(v, 1)})" if self.co else f"hold({self.num(v, 1)})"
            return [r.choice([f"box.n += abs({h}) % 3", f"if len({L}) > 2: {L}[1] += {h}", f"box.part.x += {h}", f"box.text += str({h})", f"log += str({self.num(v, 1)}) + ' '", f"log += str({h}) + box.text[:3]", f"table[1] = table.get(1, 0) + ({h})", f"t += {h}", f"seen += box.text[:2] + str({h}) + box.text[:2]"])]
        if c == 10: return [f"if {self.num(v, 1)} % {r.randrange(2, 4)} == 0:"] + I(self.block(v, 0, loop))
        if c == 11: return ([f"if len({L}) < 60: {L}.append({self.num(v, 1)})"] if v["grow"] else ["if t > 100000: " + r.choice(["break", "continue"])] if loop else ["t += 1"])
        if c == 12: return ["try:"] + I(self.block(v, d - 1, loop)) + r.choice([["finally: t += 1"], ["except IndexError: out.append(-1000)"]])
        return self.loop(v, d - 1)
    def block(self, v, d, loop):
        v = dict(v, ints=list(v["ints"])); return sum([self.stmt(v, d, loop) for _ in range(self.r.randrange(1, 4))], [])
    def loop(self, v, d):
        r = self.r; L = r.choice(self.lists(v)); i, x, y = self.new("i"), self.new("x"), self.new("y"); w = dict(v, ints=v["ints"] + [i]); two = r.choice(self.lists(v))
        kind = r.randrange(13)
        if kind < 3: head = f"for {i} in range({r.randrange(3, 9)}):"; w["grow"] = True
        elif kind == 3: head = f"for {i} in range(len({L})):"
        elif kind == 4: head = f"for {i} in {L}:"
        elif kind == 5: head = f"for {i}, {x} in enumerate({L}):"; w["ints"].append(x)
        elif kind == 6: head = f"for {i} in {L}[{r.randrange(3)}:{r.choice(['', '6', '-1'])}]:"
        elif kind == 7: head = f"for {i}, {x} in zip({L}, {two}):"; w["ints"].append(x)
        elif kind == 8: return [f"{i} = 0", f"while {i} < len({L}) and {i} < 50:"] + I(self.body(w, d)) + [f"    {i} += 1"]
        elif kind == 9: head = f"for {i}, {x} in {r.choice(['table', 'box.table'])}.items():"; w["ints"].append(x)
        elif kind == 10: head = f"for {i} in reversed({L}):"
        elif kind == 11: return [f"for {y} in words:"] + I([f"{i} = len({y})"] + self.body(w, d))
        else: return [f"for {y} in box.grid:"] + I([f"for {i} in {y}:"] + I(self.body(w, d)))
        w["grow"] = w.get("grow", False) and kind < 3
        return [head] + I(self.body(w, d))
    def body(self, v, d):
        b = self.block(v, d, True); v = dict(v, ints=list(v["ints"])); b.insert(self.r.randrange(len(b) + 1) if not b[0].startswith(("for", "while", "if", "try", "    ")) and len(b) < 3 else 0, self.wait())
        b = [re.sub(r"if t > 100000: (break|continue)", "t += 1", x) for x in b]
        return b + [f"out.append({self.num(v)})"]
    # ------------------------------------------------ the observer in its form
    def observer(self, k):
        r = self.r; v = dict(ints=["1"], lists=["box.items"] * 2 + ["xs", "box.grid[0]", "box.part.more"], grow=False); s = []
        for a, src in r.sample([("a", "box.items"), ("b", "xs"), ("c", "box.grid[1]"), ("own", "[4, 2, 7, 5]")], r.randrange(3)): s.append(f"{a} = {src}"); v["lists"] = v["lists"] + [a, a]
        if r.random() < .3: s.append("held = box"); v["lists"] = v["lists"] + ["held.items"]
        s += self.loop(v, 2) + (self.loop(v, 1) if r.random() < .5 else [])
        start = ["global log", "out: list[int] = []", "t, seen = 0, ''"]; end = 'return f"{t} {seen} {out}"'; co = "async " if self.co else ""; form = r.choice(["function", "function", "method", "closure", "generator", "module"] if not self.co else ["function", "function", "method", "closure"])
        if form == "function": return f"o{k}", [f"{co}def o{k}() -> str:"] + I(start + s + [end]), []
        if form == "method": return f"box.o{k}", [], [f"{co}def o{k}(self) -> str:"] + I(start + s + [end])
        if form == "closure":
            t = [re.sub(r"\bt \+= ", "t += ", x) for x in s]
            return f"o{k}", [f"{co}def o{k}() -> str:"] + I(start + [f"{co}def inner():"] + I(["global log", "nonlocal t, seen"] + t) + [("await " if self.co else "") + "inner()", end]), []
        if form == "generator": return f"o{k}", [f"def g{k}(out: list[int]):"] + I(["global log", "t, seen = 0, ''"] + [re.sub(r"^(\s*)out\.append\((.*)\)$", r"\1yield \2", x) for x in s] + ["yield t"]) + [f"def o{k}() -> str:"] + I(["out: list[int] = []", f"for q in g{k}(out): out.append(q)", 'return str(out)']), []
        return None, start[1:] + s + ['print(t, seen, out)'], []

def program(seed):
    r = random.Random(seed); mode = r.choice(list(MODES)); m = Make(r, mode); code, begin, stop = MODES[mode]
    ch = [m.change() for _ in range(r.randrange(3, 14))]; changes = sum([[f"{'if' if i == 0 else 'elif'} k == {i}:"] + I(c) for i, c in enumerate(ch)], [])
    obs = [m.observer(k) for k in range(5)]; methods = sum([I(o[2]) for o in obs], [])
    if m.co: methods += ["    async def rest(self): await step()"]; code += "async def pause(): await step()\nasync def hold(v: int) -> int:\n    await step()\n    return v\n"
    else: code += "def hold(v: int) -> int:\n    step()\n    return v\n"
    head = HEAD.replace("OBSERVER_METHODS\n", "\n".join(methods) + "\n").replace("CHANGES\n", "\n".join(I(changes)) + "\n")
    if m.co: head = head.replace("    def pause(self): step()\n", "").replace("    else: step()\n", "    else: change()\n")
    fresh = ["box = Box()", "log = ''", "n, turns[0] = 7, 0", "xs = [2, 7, 1, 8, 2, 8, 1, 8]", 'words[:] = ["one", "two", "three", "a word that is longer than fifteen bytes"]', "table.clear()", "table.update({0: 1, 1: 3, 2: 5})"]
    after = ["print(name(e))"]; state = "print(box.items, box.n, box.text, sorted(box.table.items()), box.grid, box.part.x, box.part.more, sorted(box.flags), n, xs, words, sorted(table.items()), log, turns[0])"
    lines = [head, code, "def fresh():", *I(["global box, n, xs, log"] + fresh)]
    for call, text, _ in obs:
        if call: lines += text
    if m.co:
        lines += ["async def main():"]
        for call, _, _ in obs: lines += I(["fresh()"] + begin.split("\n") * bool(begin) + [f"try: print(await {call}())", "except Exception as e: print(name(e))"] + stop.split("\n") * bool(stop) + [state])
        lines += ["asyncio.run(main())"]
    else:
        for call, text, _ in obs:
            lines += ["fresh()"] + begin.split("\n") * bool(begin) + (["try: print(" + call + "())"] if call else ["try:"] + I(text)) + ["except Exception as e: print(name(e))"] + stop.split("\n") * bool(stop) + [state]
    return mode, "\n".join(lines) + "\n"

def main():
    a = sys.argv[1:]; jobs, keep = 4, None
    if "-j" in a: i = a.index("-j"); jobs = int(a[i + 1]); del a[i:i + 2]
    if "--keep" in a: i = a.index("--keep"); keep = Path(a[i + 1]); del a[i:i + 2]; keep.mkdir(parents=True, exist_ok=True)
    if len(a) < 3: sys.exit(__doc__)
    cypra, first, count = str(Path(a[0]).resolve()), int(a[1]), int(a[2]); bad = dead = refused = order = 0; modes, seen = {}, {}
    with tempfile.TemporaryDirectory(prefix="rthr", ignore_cleanup_errors=True) as d:
        env = dict(os.environ, PYTHONUTF8="1", CYPRA_CACHE=str(Path(d) / "cache"))
        def run(cmd, limit):
            try: p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=limit, env=env, stdin=subprocess.DEVNULL); return p.returncode, p.stdout, p.stderr
            except subprocess.TimeoutExpired: return -99, "", "does not end"
        def one(seed):
            mode, t = program(seed); f = Path(d) / f"p{seed}"; f.with_suffix(".py").write_text(t, encoding="utf-8"); f.with_suffix(".cyp").write_text(t, encoding="utf-8")
            want = run([sys.executable, str(f.with_suffix(".py"))], 60)
            if want[0]: return seed, mode, t, "cpython", want[2][-300:]
            exe = str(f) + ".exe"; b = run([cypra, "build", str(f.with_suffix(".cyp")), "-o", exe], 600)
            if b[0]: return seed, mode, t, "refused", (b[1] + b[2])[:500]
            got = run([exe], 60); os.unlink(exe)
            if got[0] or got[1] != want[1]:
                w, g = want[1].splitlines(), got[1].splitlines(); open_order = "dictionary keys changed during iteration"
                # every observer prints two lines: what it saw, and what the shared things are afterwards
                if not got[0] and len(w) == len(g) == 10 and all(w[i:i + 2] == g[i:i + 2] or g[i] == open_order for i in range(0, 10, 2)): return seed, mode, t, "order", ""
                k = next((k for k in range(max(len(w), len(g))) if w[k:k + 1] != g[k:k + 1]), 0)
                return seed, mode, t, "differs", f"exit {got[0]} line {k + 1}\n  python {str(w[k:k + 1])[:500]}\n  here   {str(g[k:k + 1])[:500]} {got[2][-200:]}"
            return seed, mode, t, "", ""
        with cf.ThreadPoolExecutor(jobs) as pool:
            for seed, mode, t, what, text in pool.map(one, range(first, first + count)):
                modes[mode] = modes.get(mode, 0) + 1
                if what == "differs": bad += 1
                elif what == "order": order += 1; continue
                elif what == "refused": refused += 1
                elif what == "cpython": dead += 1
                if what:
                    kind = re.sub(r"\d+", "", re.sub(r"^\S+: ", "", text))[:90] if what == "refused" else str(seed); seen[kind] = seen.get(kind, 0) + 1
                    if seen[kind] < 3: print(f"{seed} [{mode}] {what}: {text}", flush=True)
                    if keep: (keep / f"p{seed}.cyp").write_text(t, encoding="utf-8")
    print(f"{count} programs, {bad} differ, {refused} refused, {dead} that CPython does not run, {order} with an order that CPython leaves open; " + ", ".join(f"{k} {v}" for k, v in sorted(modes.items()))); sys.exit(bad > 0)
if __name__ == "__main__": main()
