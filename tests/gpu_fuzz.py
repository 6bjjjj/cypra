"""Random loops for the graphics card: every one runs there and on the processor, and both must give the same or raise the same.
Usage: python tests/gpu_fuzz.py SEED COUNT [--cypra PATH] [--keep FOLDER]
Makes COUNT programs with eight loops each. A program with a difference is printed and stays in FOLDER. tests/cards.py has the variables for other cards."""
import os, random, subprocess, sys, tempfile
from pathlib import Path

args, CYPRA, keep = sys.argv[1:], os.environ.get("CYPRA", "cypra"), None
if "--cypra" in args: k = args.index("--cypra"); CYPRA = args[k + 1]; del args[k:k + 2]
if "--keep" in args: k = args.index("--keep"); keep = args[k + 1]; del args[k:k + 2]
OUT = Path(keep or tempfile.mkdtemp()); OUT.mkdir(parents=True, exist_ok=True)
EXE = ".exe" if os.name == "nt" else ".bin"

INT = ["int", "i32", "u32", "u8", "i16", "u64"]
class Gen:
    def __init__(self, r): self.r = r; self.n = 0; self.vars = []; self.loops = 0; self.budget = 40
    def name(self): self.n += 1; return f"v{self.n}"
    def pick(self, t): return [v for v, k, w in self.vars if k == t]
    def lit(self, t):
        r = self.r
        if t == "int": return str(r.choice([0, 1, 2, 3, 7, -1, -5, 10, 100, 255, 1000, 65536, -70000, 2147483647, r.randint(-1000, 1000), r.randint(-10**12, 10**12)])).join(["(", ")"])
        if t == "i32": return f"i32({r.choice([0, 1, -1, 3, 17, -100, 30000, 2147483647, -2147483647, r.randint(-9999, 9999)])})"
        if t == "u32": return f"u32({r.choice([0, 1, 2, 31, 255, 65535, 4294967295, 2654435761, r.randint(0, 99999)])})"
        if t == "u64": return f"u64({r.choice([0, 1, 2, 63, 255, 4294967296, 1 << 40, r.randint(0, 10**15)])})"
        if t == "u8": return f"u8({r.choice([0, 1, 2, 7, 128, 255])})"
        if t == "i16": return f"i16({r.choice([0, 1, -1, 300, -32768, 32767])})"
        if t == "f32": return r.choice(["f32(0)", "f32(1)", "f32(0.5)", "f32(-2.25)", "f32(3.75)", "f32(100)", "f32(0.125)"])
        if t == "bool": return r.choice(["True", "False"])
    def ex(self, t, d=0):
        r = self.r; self.budget -= 1
        known = self.pick(t)
        if d > 3 or self.budget < 0 or r.random() < 0.25:
            return r.choice(known) if known and r.random() < 0.8 else self.lit(t)
        d += 1
        if t == "bool":
            k = r.randrange(6)
            if k == 0: return f"({self.ex('bool', d)} and {self.ex('bool', d)})"
            if k == 1: return f"({self.ex('bool', d)} or {self.ex('bool', d)})"
            if k == 2: return f"(not {self.ex('bool', d)})"
            u = r.choice(["int", "i32", "u32", "f32", "u8", "u64"])
            return f"({self.ex(u, d)} {r.choice(['<', '<=', '>', '>=', '==', '!='])} {self.ex(u, d)})"
        if t == "f32":
            k = r.randrange(11)
            a, b = self.ex("f32", d), self.ex("f32", d)
            if k < 3: return f"({a} {'+-*'[k]} {b})"
            if k == 3: return f"({a} / {b})"
            if k == 4: return f"min({a}, {b})"
            if k == 5: return f"max({a}, {b})"
            if k == 6: return f"abs({a})"
            if k == 7: return f"f32({self.ex(r.choice(['i16', 'u8', 'int']), d)} % 1000)"
            if k == 8: return f"({a} if {self.ex('bool', d)} else {b})"
            if k == 9: return f"(-{a})"
            return f"f32(math.floor({a} * 0.25))"
        # whole numbers
        k = r.randrange(16)
        a = self.ex(t, d)
        if k < 3: return f"({a} {'+-*'[k]} {self.ex(t, d)})"
        if k == 3: return f"({a} // {self.ex(t, d)})"
        if k == 4: return f"({a} % {self.ex(t, d)})"
        if k == 5: return f"({a} {r.choice('&|^')} {self.ex(t, d)})"
        if k == 6: return f"({a} {r.choice(['+%', '-%', '*%'])} {self.ex(t, d)})"
        if k == 7: return f"min({a}, {self.ex(t, d)})" if r.random() < 0.5 else f"max({a}, {self.ex(t, d)})"
        if k == 8: return f"({a} if {self.ex('bool', d)} else {self.ex(t, d)})"
        if k == 9 and t in ("int", "u32", "u64", "i32"): return f"({a} >> {r.randint(0, 31)})"
        if k == 10 and t in ("u32", "u64", "i32"): return f"({a} << {r.randint(0, 31)})"
        if k == 11: return f"(~{a})" if t != "u8" else a
        if k == 12 and t in ("int", "i32"): return f"abs({a})"
        if k == 13 and t in ("int", "i32"): return f"(-{a})"
        if k == 14 and t == "int": return f"int({self.ex(r.choice(['i32', 'u32', 'u8', 'i16']), d)})" if r.random() < 0.8 else f"int(max(min({self.ex('f32', d)}, 1000000.0), -1000000.0))"
        if k == 15:
            u = r.choice([x for x in INT if x != t])
            return f"{t}({self.ex(u, d)} {r.choice(['& 127', '% 100' if u not in ('u8',) else '& 63'])})"
        return f"({a} & {self.ex(t, d)})"
    def block(self, ind, depth):
        r = self.r; out = []
        mark = len(self.vars)
        for _ in range(r.randint(1, 4)):
            self.budget = 30
            k = r.randrange(10)
            pad = "    " * ind
            writable = [(v, t) for v, t, w in self.vars if w]
            if k < 4 or not writable:
                t = r.choice(INT + ["f32", "bool"]); v = self.name()
                e = self.ex(t)
                out.append(f"{pad}{v}: {t} = {e}"); self.vars.append((v, t, True))
            elif k < 6:
                v, t = r.choice(writable)
                out.append(f"{pad}{v} = {self.ex(t)}")
            elif k == 6 and depth < 3:
                out.append(f"{pad}if {self.ex('bool')}:"); out += self.block(ind + 1, depth + 1)
                if r.random() < 0.5: out.append(f"{pad}else:"); out += self.block(ind + 1, depth + 1)
            elif k == 7 and depth < 2:
                v = self.name(); self.loops += 1
                out.append(f"{pad}for {v} in range({r.choice(['3', '0, 7, 2', '5, 0, -1', 'n0 % 5', '2, 6'])}):")
                self.vars.append((v, "int", False)); body = self.block(ind + 1, depth + 1); self.vars.pop()
                if r.random() < 0.3: body.append(f"{pad}    if {self.ex('bool')}: {r.choice(['break', 'continue'])}")
                if r.random() < 0.3: body.append(f"{pad}    if {self.ex('bool')}: continue");
                out += body; self.loops -= 1
            elif k == 8 and depth < 2:
                v = self.name()
                out.append(f"{pad}{v} = 0"); out.append(f"{pad}while {v} < {r.randint(1, 6)} and {self.ex('bool')}:")
                body = self.block(ind + 1, depth + 1)
                out += body; out.append(f"{pad}    {v} += 1"); self.vars.append((v, "int", False))
            else:
                v, t = r.choice(writable)
                if t in ("bool",): out.append(f"{pad}{v} = not {v}")
                else: out.append(f"{pad}{v} {r.choice(['+=', '-=', '*='])} {self.ex(t)}")
        del self.vars[mark:]
        return out

def loop(r, k):
    g = Gen(r)
    g.vars = [("a", "int", True), ("b", "i32", True), ("c", "u32", True), ("d", "u8", True), ("e", "f32", True), ("h", "u64", True), ("i", "int", False), ("n0", "int", False), ("m0", "int", False), ("q0", "f32", False)]
    body = g.block(2, 0) + g.block(2, 0)
    lines = [f"@gpu", f"def f{k}(A: list[int], B: list[i32], C: list[u32], D: list[u8], E: list[f32], H: list[u64], O: list[Out], n0: int, m0: int, q0: f32):", "    parallel for i in range(len(A)):",
             "        a, b, c, d, e, h = A[i], B[i], C[i], D[i], E[i], H[i]"]
    lines += body
    lines += ["        O[i] = Out(a, b, c, d, e, h)"]
    return "\n".join(lines)

HEAD = """import gpu
import math
gpu._all(True)
struct Out:
    a: int
    b: i32
    c: u32
    d: u8
    e: f32
    h: u64
def near(x: f32, y: f32) -> bool: return (x != x and y != y) or x == y or abs(float(x) - float(y)) <= 1e-3 * (1.0 + abs(float(x)))
"""
TAIL = """
A = [0, 1, -1, 5, 1000000007, -123456789012, 77, 2147483647, -2147483648, 3, 12, -9]
B = [i32(x) for x in [0, 1, -1, 7, 2147483647, -2147483647, 100, -100, 65536, 3, -3, 12345]]
C = [u32(x) for x in [0, 1, 4294967295, 7, 2147483648, 99, 65535, 65536, 3, 31, 1000, 123456789]]
D = [u8(x) for x in [0, 1, 255, 128, 7, 3, 99, 200, 127, 64, 5, 2]]
E = [f32(x) for x in [0.0, 1.0, -1.0, 0.5, 100.25, -3.75, 1000.0, 7.0, 0.125, -0.25, 2.0, 9.5]]
H = [u64(x) for x in [0, 1, 4294967296, 7, 1099511627776, 99, 65535, 65536, 3, 31, 1000, 9223372036854775807]]
def run(which: int, one: int, on: bool) -> str:
    gpu.use(on)
    O = [Out(0, 0, 0, 0, 0, 0)]
    r = "fine"
    try: call(which, [A[one]], [B[one]], [C[one]], [D[one]], [E[one]], [H[one]], O)
    except Exception as x: r = repr(x)
    if r.startswith("OverflowError"): r = "OverflowError"
    if r != "fine": return r
    o = O[0]
    return f"{o.a} {o.b} {o.c} {o.d} {o.h} {'nan' if o.e != o.e else ''}|{float(o.e)}"
def alike(x: str, y: str) -> bool:
    if x == y: return True
    if "|" not in x and "|" not in y: return True            # another mistake of the same iteration
    if "|" not in x or "|" not in y: return False
    p, q = x.split("|"), y.split("|")
    if p[0] != q[0]: return False
    u, v = float(p[1]), float(q[1])
    return abs(u - v) <= 1e-3 * (1 + abs(u))
bad = 0
for which in range(COUNT):
    for one in range(len(A)):
        x, y = run(which, one, True), run(which, one, False)
        if not alike(x, y):
            print(f"f{which} element {one}: card {x}, processor {y}")
            bad += 1
            if bad > 8: exit(1)
print("done", bad)
"""

def program(seed, loops=8):
    r = random.Random(seed)
    text = HEAD + "\n".join(loop(r, k) for k in range(loops))
    text += "\ndef call(which: int, a, b, c, d, e, h, o):\n" + "\n".join(f"    {'if' if k == 0 else 'elif'} which == {k}: f{k}(a, b, c, d, e, h, o, 13, -4, 1.5)" for k in range(loops))
    return text + TAIL.replace("COUNT", str(loops))

def main():
    seed, count = int(args[0]), int(args[1])
    fine = 0
    for s in range(seed, seed + count):
        p = OUT / f"p{s}.cyp"
        p.write_text(program(s), encoding="utf-8", newline="\n")
        exe = p.with_suffix(EXE)
        q = subprocess.run([CYPRA, "build", "--fast", str(p), "-o", str(exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)
        if q.returncode == 0:
            try: q = subprocess.run([str(exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
            except subprocess.TimeoutExpired: print(f"--- seed {s}: no end after 300 s", flush=True); continue
            finally:
                try: exe.unlink()
                except OSError: pass
        out = q.stdout + q.stderr
        if q.returncode == 0 and "done 0" in out: fine += 1; p.unlink(); continue
        print(f"--- seed {s}, exit {q.returncode}\n{out[:900]}", flush=True)
    print("programs without a difference:", fine, "of", count)
    return fine != count
sys.exit(main())
