"""gpu_own_fuzz.py EXE SEED COUNT [FOLDER]     random loops in which every iteration changes only its own elements, started many times with the same or with other numbers.
Every program runs with CYPRA_PTX_OWN=off (each start for itself), as it is, and =patient (starts wait for each other however slow this computer is); all must print the
same. On a computer without an NVIDIA card this says something only when nvcuda.dll / libcuda.so.1 is replaced by one that executes PTX."""
import os, random, subprocess, sys, tempfile
exe, seed, count = os.path.abspath(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]); room = sys.argv[4] if len(sys.argv) > 4 else tempfile.mkdtemp()
R = random.Random(seed)
F, U, I, B, Y = "f32", "u32", "i32", "bool", "u8"
def pick(v): return R.choice(v)
class Loop:
    """one @gpu function: ps[i] is a struct with random fields, q has two (or three) places for every iteration, r and t are only read"""
    def __init__(self, n):
        self.n, self.fields = n, [(f"a{k}", pick([F, F, F, U, U, I, B, Y])) for k in range(R.randint(1, 6))]
        self.q, self.names, self.temps = R.randint(1, 3), [], 0
        self.whole = R.random() < .4             # works on a copy and writes it back
    def place(self): return pick(["p" if self.whole else "ps[i]"])
    def f(self, d):
        k = R.randrange(14 if d else 6)
        mine = [f"{self.place()}.{n}" for n, t in self.fields if t == F] + [n for n, t in self.names if t == F]
        if k < 3 and mine: return pick(mine)
        if k == 3: return f"r[{pick(['i', 'i', 'n - 1 - i', 'i // 2'])}]"
        if k == 4: return pick(["dt", "dt", "f32(0.5)", "f32(1.25)", "f32(step & 3)"])
        if k <= 5: return pick(["f32(0.75)", "dt", "f32(i & 7)"])
        a, b = self.f(d - 1), self.f(d - 1)
        if k < 8: return f"({a} + {b})"
        if k == 8: return f"({a} - {b})"
        if k < 11: return f"({a} * {b})"
        if k == 11: return f"min({a}, {b})" if R.random() < .5 else f"max({a}, {b})"
        if k == 12: return f"({a} / (abs({b}) + 0.5))"
        return f"({a} if {self.b(1)} else {b})"
    def u(self, d):
        k = R.randrange(13 if d else 6)
        mine = [f"{self.place()}.{n}" for n, t in self.fields if t == U] + [f"u32({self.place()}.{n})" for n, t in self.fields if t == Y] + [n for n, t in self.names if t == U] + [f"q[{self.at(j)}]" for j in range(self.q)]
        if k < 4: return pick(mine)
        if k == 4: return pick(["u32(step & 0xFFFF)", "u32(i)", "u32(7)", "u32(2654435769)"])
        if k == 5: return f"t[int({pick(mine)} & 15)]"
        a, b = self.u(d - 1), self.u(d - 1)
        if k < 9: return f"({a} {pick(['+%', '-%', '*%'])} {b})"
        if k == 9: return f"({a} {pick(['^', '&', '|'])} {b})"
        if k == 10: return f"({a} {pick(['>>', '<<'])} {R.randint(1, 17)})"
        if k == 11: return f"({a} % {R.randint(2, 99)})"
        return f"({a} if {self.b(1)} else {b})"
    def b(self, d):
        k = R.randrange(7)
        mine = [f"{self.place()}.{n}" for n, t in self.fields if t == B] + ["on"]
        if k == 0: return pick(mine)
        if k < 3: return f"{self.f(max(d - 1, 0))} {pick(['<', '>', '<='])} {self.f(max(d - 1, 0))}"
        if k < 5: return f"{self.u(max(d - 1, 0))} {pick(['<', '>', '=='])} {self.u(max(d - 1, 0))}"
        if k == 5: return f"{self.u(0)} & 1 == 1"
        return f"i % {R.randint(2, 5)} == {R.randint(0, 1)}"
    def at(self, j): return pick([f"{self.q} * i + {j}", f"i * {self.q} + {j}"]) if self.q > 1 else "i"
    def value(self, t):
        if t == F: return self.f(3)
        if t == U: return self.u(3)
        if t == Y: return f"u8({self.u(2)} & 255)"
        if t == I: return f"i32(int({self.u(2)} & 0xFFFFF) - 9000)"
        return self.b(2)
    def line(self, d, loop):
        k = R.randrange(12)
        pad = lambda v: ["    " + x for x in v]
        if k < 5:
            n, t = pick(self.fields); return [f"{self.place()}.{n} = {self.value(t)}"]
        if k == 5:
            fs = [n for n, t in self.fields if t == F]
            if fs: return [f"{self.place()}.{pick(fs)} {pick(['+=', '-=', '*='])} {self.f(2)}"]
        if k < 8: return [f"q[{self.at(R.randrange(self.q))}] = {self.u(3)}"]
        if k == 8:
            self.temps += 1; t = pick([F, U]); v = self.value(t); self.names.append((f"v{self.temps}", t)); return [f"v{self.temps} = {v}"]
        if d == 0: return [f"q[{self.at(0)}] ^= {self.u(1)}"]
        keep = list(self.names)
        if k == 9:
            a = self.lines(d - 1, R.randint(1, 3), loop); self.names = list(keep); b = self.lines(d - 1, R.randint(1, 2), loop) if R.random() < .5 else []; self.names = keep
            return [f"if {self.b(2)}:"] + pad(a) + (["else:"] + pad(b) if b else [])
        if k == 10:
            self.temps += 1; v = f"k{self.temps}"; a = self.lines(d - 1, R.randint(1, 2), True); self.names = keep
            return [f"for {v} in range({pick(['3', '5', 'm', 'len(t) // 4'])}):"] + pad(a)
        if not loop and R.random() < .5: return [f"if {self.b(1)}:"] + pad((["ps[i] = p"] if self.whole and R.random() < .5 else []) + ["continue"])
        return [f"{self.place()}.{self.fields[0][0]} = {self.value(self.fields[0][1])}"]
    def lines(self, d, n, loop=False): return sum((self.line(d, loop) for _ in range(n)), [])
    def text(self):
        body = (["p = ps[i]"] if self.whole else []) + self.lines(2, R.randint(2, 6)) + (["ps[i] = p"] if self.whole else [])
        zero = {F: "f32(i % 11) * 0.37 - 1.5", U: "u32(i * 40503 + 17)", I: "i32(i - 40)", B: "i % 3 == 0", Y: "u8(i * 7 & 255)"}
        s = f"struct S{self.n}:\n" + "".join(f"    {n}: {t}\n" for n, t in self.fields)
        s += f"@gpu\ndef f{self.n}(ps: gpu.Array[S{self.n}], q: gpu.Array[u32], r: gpu.Array[f32], t: gpu.Array[u32], dt: f32, step: int, m: int, on: bool):\n    n = len(ps)\n    parallel for i in range(n):\n" + "".join("        " + x + "\n" for x in body)
        s += f"def run{self.n}(n: int):\n    ps, q = gpu.array([S{self.n}({', '.join(zero[t] for _, t in self.fields)}) for i in range(n)]), gpu.array([u32(i * 7 + 3) for i in range({self.q} * n)])\n"
        s += "    r, t = gpu.array([f32(i % 13) * 0.21 - 1.0 for i in range(n)]), gpu.array([u32(i * i + 5) for i in range(16)])\n"
        for c in [R.randint(1, 12) for _ in range(4)] + [R.randint(60, 70)]:
            way = R.randrange(4)
            a = ["0.25, 7, 3, True", "0.25 + 0.125 * f32(k), k, 3, True", "0.5, k * k - 9, 3, k % 3 == 0", "0.5, 1, k % 6, k < 4"][way]
            s += f"    for k in range({c}): f{self.n}(ps, q, r, t, {a})\n" + pick(["", "", "    print(q[1])\n", "    q[0] = 5\n", "    r[1] = r[0]\n", "    gpu.sync()\n"])
        s += f"    print({self.n}, [repr(x) for x in ps.tolist()], q.tolist())\n"
        return s
bad = 0
for i in range(count):
    loops = [Loop(k) for k in range(6)]
    text = "import gpu\ngpu._all(True)\n" + "\n".join(l.text() for l in loops) + "\n" + "".join(f"run{k}({R.choice([2, 5, 40, 257, 300])})\n" for k in range(6))
    name = os.path.join(room, f"own_{seed}_{i}"); open(name + ".cyp", "w", newline="\n").write(text)
    r = subprocess.run([exe, "build", name + ".cyp", "-o", name + ".exe"], capture_output=True, text=True, errors="replace")
    if r.returncode: print(name, "is not translated:", (r.stderr + r.stdout)[:1500]); bad += 1; continue
    out = {}
    for way in ["off", "", "patient"]:
        p = subprocess.run([name + ".exe"], capture_output=True, text=True, errors="replace", env={**os.environ, "CYPRA_PTX_OWN": way})
        out[way] = p.stdout + (f"\n{p.returncode} {p.stderr[-600:]}" if p.returncode else "")
    if len(set(out.values())) > 1:
        bad += 1; print(name, "differs"); [open(f"{name}_{w or 'as_it_is'}.txt", "w").write(x) for w, x in out.items()]
    elif "\n" + "0 [" not in "\n" + out["off"]: print(name, "says", out["off"][-500:]); bad += 1
    else:
        for x in (name + ".cyp", name + ".exe"):
            try: os.remove(x)
            except OSError: pass
print(f"seed {seed}: {count} programs with 6 loops each, {bad} wrong")
sys.exit(bad > 0)
