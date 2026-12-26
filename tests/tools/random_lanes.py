"""random_lanes.py [--cypra PATH] [--count N] [--seed S] [-j N] [--cores]     loops whose rounds run side by side (cgen/apart.rs) or that wrap around at an edge (cgen/edges.rs) against the same loops one by one

Makes random programs with loops that sum up in inner loops: @gpu functions on the processor and ordinary functions with lists, arrays with one and two dimensions, f32, f64, i32 and structs, sizes around
multiples of 64 and 0, conditions, divisors that are 0 in one place, arrays that are read and written, variables that are used after the loop. Each program runs with CYPRA_LANES=off and without; the
output (bits of all numbers, exceptions and what had been stored until then) must be the same. The first program that differs is kept in random_lanes_N.cyp.
With --cores the second run also shares its loops among all cores (--cores), even where that does not pay; the first one never does."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
def option(n, d): return sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CYPRA, COUNT, SEED, JOBS = option("--cypra", os.environ.get("CYPRA", "cypra")), int(option("--count", 100)), int(option("--seed", 1)), int(option("-j", 4))
CORES, SHARED = "--cores" in sys.argv, r"\bcy_loop_share"
class Program:
    def __init__(self, seed):
        self.r = random.Random(seed); self.n = 0
        self.t = self.r.choice(["f32", "f32", "f32", "float"]); self.lit = (lambda x: f"f32({x})") if self.t == "f32" else (lambda x: f"{x}")
    def pick(self, *a): return self.r.choice(a)
    def expr(self, names, depth=0):
        """a number from the variables `names`"""
        r = self.r.random()
        if depth > 2 or r < 0.35: return self.r.choice(names)
        if r < 0.45: return self.lit(self.pick("0.5", "2.0", "-1.25", "0.1", "3.0"))
        a, b = self.expr(names, depth + 1), self.expr(names, depth + 1)
        if r < 0.85: return f"({a} {self.pick('+', '-', '*', '*', '+')} {b})"
        if r < 0.9: return f"({a} if {b} > {self.lit('0.3')} else {b})"
        if r < 0.95: return f"gpu.sqrt({a} * {a} + {self.lit('0.01')})" if self.gpu else f"{self.t}(math.sqrt({a} * {a} + {self.lit('0.01')}))"
        return f"({a} / ({b} * {b} + {self.lit('0.5')}))" if self.r.random() < 0.6 else f"({a} / {b})"
    def text(self):
        r = self.r; self.gpu = self.t == "f32" and r.random() < 0.45       # (cards are slow with 64 bits, the compiler refuses that)
        N, M, K = r.choice([0, 1, 5, 63, 64, 65, 66, 127, 128, 129, 150, 200]), r.choice([1, 63, 64, 65, 66, 130, 140, 255, 300, 515, 1023, 1024, 1027, 2050]), r.choice([0, 1, 2, 7, 33, 34, 40, 50])
        two = r.random() < 0.45                                  # two dimensions
        T = self.t; o = ["import gpu, math, bits", ""]
        if r.random() < 0.5: self.struct = True; o += (["made = [0]"] if not self.gpu else []) + ["struct P:", f"    x: {T}", f"    y: {T}", f"    m: {T}"] + (["", f"def __init__(self, x: {T}, y: {T}, m: {T}):".rjust(0)] and [f"    def __init__(self, x: {T}, y: {T}, m: {T}):", "        self.x = x", f"        self.y = y if x > y else y * {self.lit('0.5')}", "        self.m = m"] + (["        made[0] += 1"] if r.random() < 0.4 else []) if not self.gpu and r.random() < 0.7 else []) + [""]
        else: self.struct = False
        A1, A2 = (f"gpu.Array[{T}]", f"gpu.Array2[{T}]") if self.gpu else (f"list[{T}]", f"list[{T}]")
        AP = "gpu.Array[P]" if self.gpu else "list[P]"
        self.second = self.object = self.flags = False
        args = [f"out: {A2 if two else A1}", f"a: {A2}", f"b: {A2}", f"c: {A1}"] + ([f"ps: {AP}"] if self.struct else []) + ["n: int", "m: int", "k: int", f"dt: {T}"]
        at = (lambda x, i, j, w: f"{x}[{i}, {j}]") if self.gpu else (lambda x, i, j, w: f"{x}[({i}) * {w} + {j}]")
        if self.gpu: o.append("@gpu")
        head = len(o); o.append(f"def f({', '.join(args)}):")
        def body(ind, i, j):
            """the statements of one element; i, j: its place"""
            s, me = [], []
            sums = [f"s{q}" for q in range(r.choice([1, 1, 2, 3]))]
            outer = ["dt"]
            if r.random() < 0.5: s.append(f"w = c[{j}]"); outer.append("w")
            if self.struct and r.random() < 0.6: s.append(f"p = ps[{j}]"); outer += ["p.x", "p.y"]; me.append("p")
            if r.random() < 0.5:                                # no inner loop, only numbers and divisions
                names = outer + [f"c[{j}]"] + ([f"{T}({j})"] if r.random() < 0.5 else [])
                for q in sums: s.append(f"{q} = {self.expr(names)}"); names.append(q)
                place = at("out", i, j, "m") if two else f"out[{j}]"
                s.append(r.choice([f"{place} = {self.expr(names)} / {self.expr(names)}", f"{place} += {names[-1]} / c[{j}]", f"{place} = {names[-1]} / dt"]))
                if r.random() < 0.3 and not two and not self.gpu: s.append(f"o.total = {names[-1]}"); self.object = True
                if r.random() < 0.3 and not two and not self.gpu: s.append(f"{self.pick('d', 'out')}[{j}] = c[{j}] / ({names[-1]} * {names[-1]} + {self.lit('0.1')})"); self.second = True
                if r.random() < 0.3 and not two and not self.gpu: s.append(f"d[{j}] = {names[-1]} / ({self.expr(names)} + {self.lit('0.7')})"); self.second = True
                if "p" in me and r.random() < 0.6: s += [f"p.x = {names[-1]}", f"ps[{j}] = p"]
                elif self.struct and not self.gpu and not two and r.random() < 0.8: s.append(f"ps[{j}] = P({names[-1]}, {self.expr(names)}, {self.expr(names)} / {self.expr(names)})")
                if r.random() < 0.8 and not self.gpu and not two: s.insert(r.randrange(len(s)) if len(s) > 1 else 0, f"flags {self.pick('|', '&')}= {self.pick(f'int(c[{j}] > dt) << {j} % 7', f'{j}', f'3 if c[{j}] < dt else 5')}"); self.flags = True
                return [ind + x for x in s]
            for q in sums: s.append(f"{q} = {self.pick(self.lit('0.0'), self.lit('1.0'), 'dt')}")
            inner, names = [], outer + sums
            kind = r.random()
            if self.struct and kind < 0.3:
                head = "for q in ps:"; inner += [f"dx = q.x - {r.choice(outer)}", f"dy = q.y * {r.choice(outer)}"]; names += ["dx", "dy", "q.m"]
            else:
                head = f"for z in range({self.pick('k', 'k', '1, k', '0, k, 2')}):"
                if two and i and r.random() < 0.7: inner.append(f"u = {at('a', i, 'z', 'k')}"); names.append("u")
                if r.random() < 0.85: inner.append(f"v = {at('b', 'z', j, 'm')}"); names.append("v")
                else: inner.append(f"v = {T}(z)"); names.append("v")
            if r.random() < 0.3: inner.append(f"e = {self.expr(names)}"); names.append("e")
            for q in sums:
                x = self.expr(names)
                line = r.choice([f"{q} += {x}", f"{q} = {q} + {x}", f"{q} += {x}", f"{q} = {q} * {self.lit('0.5')} + {x}"])
                inner.append(line if r.random() < 0.8 else f"if {self.expr(names)} > {self.lit('0.4')}: {line}")
            if "p" in me and r.random() < 0.5: inner.append(f"p.{self.pick('x', 'y')} += {self.expr(names)} * dt")
            s.append(head); s += ["    " + x for x in inner]
            if r.random() < 0.25: s.append(f"for z in range(k): {sums[0]} += {at('b', 'z', j, 'm')} * dt")
            if r.random() < 0.2: s.append(f"if {sums[0]} < {self.lit('0.0')}: {sums[0]} = -{sums[0]}")
            place = at("out", i, j, "m") if two else f"out[{j}]"
            s.append(r.choice([f"{place} = {self.expr(sums + outer)}", f"{place} += {sums[-1]}", f"{place} = {sums[0]}"]))
            if "p" in me and r.random() < 0.6: s.append(f"ps[{j}] = p")
            elif self.struct and r.random() < 0.3: s.append(f"ps[{j}].{self.pick('x', 'm')} += {sums[0]} * dt")
            return [ind + x for x in s]
        writes_ps = lambda lines: any(x.strip().startswith("ps[") for x in lines)
        P = "parallel for" if self.gpu else "for"
        if two:
            b = body("            ", "i", "j")
            if writes_ps(b): b = [x for x in b if not x.strip().startswith("ps[")]
            o += [f"    {P} i in range(n):", "        for j in range(m):", *b]
        else:
            b = body("        ", None, "j")
            if writes_ps(b) and any("in ps:" in x for x in b): b = [x for x in b if not x.strip().startswith("ps[")]
            o += (["    flags = 6"] if self.flags else []) + [f"    {P} j in range(m):", *b] + (["    print(flags)"] if self.flags else [])
        if self.second: o[head] = o[head].replace("n: int", f"d: {A1}, n: int")
        if self.object: o[head] = o[head].replace("n: int", "o: Box, n: int"); o[1:1] = ["class Box:", f"    total: {T} = 0"]
        zero = r.random() < 0.25; Z = r.randrange(max(M, 1))
        o += ["", f"def fill(n: int, k: int) -> list[{T}]: return [{T}(((i * k) % 19 - 7) * 0.13) for i in range(n)]"]
        make = (lambda x, h, w: f"gpu.array([[{x}[i * {w} + j] for j in range({w})] for i in range({h})])" if h and w else f"gpu.zeros(({h}, {w}), {T})") if self.gpu else (lambda x, h, w: x)
        o += [f"n, m, k = {N}, {M}, {K}", f"la, lb, lc = fill(n * k, 7), fill(k * m, 11), fill(m, 5)"]
        if zero: o.append(f"lc[{Z}] = 0")
        o.append(f"a, b = {make('la', N, K)}, {make('lb', K, M)}")
        o.append("c = gpu.array(lc)" if self.gpu else "c = lc")
        o.append((f"out = gpu.zeros((n, m), {T})" if two else f"out = gpu.zeros(m, {T})") if self.gpu else f"out = [{T}(0)] * ({'n * m' if two else 'm'})")
        if self.struct: o += [f"lp = [P(lc[i], {T}(i % 7) * {self.lit('0.3')}, {T}(i % 3)) for i in range(m)]", "ps = gpu.array(lp)" if self.gpu else "ps = lp"]
        bit = "bits.f32_bits" if T == "f32" else "bits.f64_bits"
        o += ["def show(xs) -> str:", "    h = 0", f"    for x in xs: h = (h * 1000003 + int({bit}(x) % 1000000007)) % 1000000007", "    return f\"{len(xs)} {h}\""]
        # lists may be the same one under two names (gpu arrays may not: that raises)
        first = "c" if not self.gpu and not two and r.random() < 0.3 else "out"; d = r.choice(["ld", "ld", "c", first]) if self.second else ""
        if self.second: o.append(f"ld = [{T}(0)] * m")
        call = f"f({first}, a, b, c, {'ps, ' if self.struct else ''}{d + ', ' if d else ''}{'box, ' if self.object else ''}n, m, k, {self.lit('0.25')})"
        if self.object: o.append(f"box = Box()\nbox.total = 1")
        o += ["def main():", "    gpu.use(False)", "    for turn in range(2):", "        try:", f"            {call}", "        except Exception as e: print(type(e).__name__, e)"]
        flat = "out.ravel()" if two and self.gpu else "out.tolist()" if self.gpu else "out"
        o.append(f"        print(show([x for x in {flat}]))")
        if self.object: o.append("        print(show([box.total]))")
        if "made = [0]" in o: o.append("        print(made[0])")
        if not self.gpu: o.append("        print(show([x for x in c]))" + ("\n        print(show(ld))" if self.second else ""))
        if self.struct: o.append(f"        print(show([x for p in {'ps.tolist()' if self.gpu else 'ps'} for x in (p.x, p.y, p.m)]))")
        o.append("main()")
        return "\n".join(o) + "\n"
class Edge:
    """loops over a grid that wrap around at its edge (cgen/edges.rs): shifts of any size, a remainder by another number, a range that is not the whole row,
    grids smaller than the shift, conditions whose first side protects the second one, places outside of the list"""
    def __init__(self, seed): self.r = random.Random(seed)
    def text(self):
        r = self.r; p = r.choice; self.gpu = r.random() < 0.5
        T = p(["u8", "i32", "f32"]) if self.gpu else p(["int", "u8", "f32", "float"])
        H, W = p([1, 2, 3, 5, 9]), p([0, 1, 2, 3, 15, 16, 17, 18, 31, 40, 64, 65, 100]); M = p([W, W, W, W + 1, max(W - 1, 1), 7, 1, 0, -3])
        lo, hi = p(["0", "0", "0", "1", "2"] + ([] if self.gpu else ["-1", "-3"])), p(["w", "w", "w", "w - 1", "w + 1", "m"])
        whole = p([True, True, False]);
        if whole: lo, hi = "0", "w"
        size = "w" if whole or r.random() < 0.5 else "m"
        a = (lambda y, x: f"a[{y}, {x}]") if self.gpu else (lambda y, x: f"a[({y}) * w + {x}]")
        num = (lambda e: f"int({e})") if T != "int" else (lambda e: e)
        o = ["import gpu, bits", ""] + (["@gpu"] if self.gpu else [])
        o += [f"def f(a: {f'gpu.Array2[{T}]' if self.gpu else f'list[{T}]'}, b: {f'gpu.Array2[{T}]' if self.gpu else f'list[{T}]'}, h: int, w: int, m: int, t: int):"]
        o.append(f"    {'parallel for' if self.gpu else 'for'} y in range(h):"); b = []
        b.append(f"up, down = (y + h - {p([1, 1, 2])}) % h, (y + {p([1, 1, 2])}) % h")
        b.append(f"for x in range({lo}, {hi}):" if lo != "0" else f"for x in range({hi}):"); q = []
        names = []
        for n in ("l", "r", "k")[:p([1, 2, 2, 3])]:
            c = p([1, 1, 1, 2, 3, 20]); q.append(f"{n} = {p([f'(x + {size} - {c}) % {size}', f'(x + {c}) % {size}', f'(x + {c}) % {size}', f'({size} + x - {c}) % {size}', f'(x - {c}) % {size}', f'(x + {size} + {c}) % {size}'])}"); names.append(n)
        places = [a(p(["up", "y", "down"]), p(names + ["x"])) for _ in range(p([1, 2, 3, 6]))]
        q.append("n = " + " + ".join(num(e) for e in places) + p(["", "", " + x", " - y"]))
        near = lambda k: a("y", f"x + {k}" if k > 0 else f"x - {-k}" if k < 0 else "x")
        c = p([1, 2, 5]); one = T + "(1)"
        guard = p([f"n == 3 or (n == 2 and {near(0)} == {one})", f"n > 2 and {near(0)} > {one}", f"x + {c} < w and {near(c)} > {one}", f"x >= {c} and {near(-c)} > {one}", f"not (n > 1 or {near(0)} == {one})",
                   f"(x > 0 and {near(-1)} == {one}) or (x < w - 1 and {near(1)} == {one})", f"t < w and {a('y', 't')} > {one} and n > 0", f"x == t or {a('y', 'x')} < {one}", f"n % 2 == 0 and x % 3 != 1", f"n > 0 and n * x > 7"])
        if r.random() < 0.3: q.append(f"j = x + {c}"); guard = p([f"j < w and {a('y', 'j')} > {one}", f"n > 1 and j < w and {a('y', 'j')} > {one}", guard])
        place = "b[y, x]" if self.gpu else "b[y * w + x]"
        q.append(p([f"{place} = {T}(1) if {guard} else {T}(0)", f"{place} = {T}(n % 100) if {guard} else {near(0)}"]))
        if r.random() < 0.3: q.append(f"if {guard}: {place} = {T}({p(['x % 50', '3', 'n % 7'])})")
        o += ["        " + x for x in b] + ["            " + x for x in q]
        if not self.gpu and r.random() < 0.4: o += ["    " + "print(" + ", ".join(names[:2] + ["x", "n"]) + ")"] if H and W > 3 and whole else []
        o += ["", f"h, w, m, t = {H}, {W}, {M}, {p([0, 1, W - 1, W, W + 3])}", f"la = [{T}((i * i * {p([3, 5, 7])} + i) % {p([2, 4, 5])}) for i in range(h * w)]"]
        if self.gpu: o += [f"a = gpu.array([[la[i * w + j] for j in range(w)] for i in range(h)])" if W else f"a = gpu.zeros((h, w), {T})", f"b = gpu.zeros((h, w), {T})"]
        else: o += ["a = la", f"b = {p(['[%s(0)] * (h * w)' % T, '[%s(0)] * (h * w)' % T, 'la'])}"]
        show = "sum([float(x) * (i % 13 + 1) for i, x in enumerate(z)])"
        o += ["def main():", "    gpu.use(False)", "    for turn in range(2):", "        try: f(a, b, h, w, m, t)", "        except Exception as e: print(type(e).__name__, e)",
              f"        z = [x for x in b{'.ravel()' if self.gpu else ''}]", f"        print(len(z), {show}, z[:20])", "main()"]
        return "\n".join(o) + "\n"

def run_to_end(cmd, limit, **more):
    """like subprocess.run, but after the time limit the program that `cypra run` has started goes as well: it would run on for ever"""
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=os.name != "nt", **{k: v for k, v in more.items() if k != "input"})
    try: out, notes = p.communicate(more.get("input"), timeout=limit); code = p.returncode
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        else: os.killpg(p.pid, 9)
        out, notes = p.communicate(); code = "no end"
    return subprocess.CompletedProcess(cmd, code, out, notes)

PER = 6         # cases in one program: the library is compiled once for all of them
def one(seeds):
    """runs these cases in one program, each a module of its own; gives for each (seed, text, output one by one, output side by side, loops that run side by side)"""
    d = tempfile.mkdtemp(prefix="lanes"); p = os.path.join(d, "p.cyp"); texts = {}
    for s in seeds: texts[s] = (Edge if s % 3 == 0 else Program)(s).text(); open(os.path.join(d, f"c{s}.cyp"), "w", encoding="utf-8", newline="\n").write(texts[s].replace("\nmain()\n", f"\nprint('---- {s}')\nmain()\n"))
    open(p, "w", encoding="utf-8", newline="\n").write("".join(f"import c{s}\n" for s in seeds))
    env = dict(os.environ, CYPRA_STD=os.path.join(ROOT, "std"), NO_COLOR="1", CYPRA_GPU="0"); got = {}
    for way in ("off", "on"):
        more = ["--cores"] if CORES and way == "on" else []
        r = run_to_end([CYPRA, "run", *more, p], 1200, env=dict(env, CYPRA_LANES=way, **({"CY_SHARE": random.Random(seeds[0]).choice(["1", "7", "64", "130", "700"])} if more else {})), text=True, stdin=subprocess.DEVNULL)
        note = [l for l in r.stderr.splitlines() if "preparing" not in l and not l.startswith("lanes:")][:6]; parts = {x.partition("\n")[0]: x.partition("\n")[2] for x in r.stdout.split("---- ")[1:]}
        for s in seeds: got.setdefault(s, []).append((r.returncode, parts.get(str(s), ""), note if r.returncode else []))
    c = subprocess.run([CYPRA, "build", *(["--cores"] if CORES else []), "--emit-c", p], env=env, capture_output=True, text=True); side = c.stdout.count("l_ < 64") + c.stdout.count("l_ < 1024"), len(re.findall(r"for \(int p\d+ = 0; p\d+ < 2", c.stdout)), len(re.findall(SHARED, c.stdout))
    for f in os.listdir(d): os.remove(os.path.join(d, f))
    os.rmdir(d)
    if len(seeds) > 1 and any(not a[1] or a != b for a, b in got.values()): return [x for s in seeds for x in one([s])]      # refused or different: each by itself
    return [(s, texts[s], got[s][0], got[s][1], side) for s in seeds]
if __name__ == "__main__":
    bad = refused = lanes = edges = shared = errors = 0; todo = list(range(SEED, SEED + COUNT))
    with cf.ThreadPoolExecutor(JOBS) as ex:
        for part in ex.map(one, [todo[i:i + PER] for i in range(0, len(todo), PER)]):
            for seed, text, a, b, side in part:
                lanes += side[0] > 0; edges += side[1] > 0; shared += side[2] > 0
                if not a[1]: refused += 1; print(f"{seed}: refused: {' | '.join(a[2])[:230]}") if refused <= 5 else None
                errors += "Error" in a[1]
                if a != b:
                    bad += 1; name = f"random_lanes_{seed}.cyp"; open(name, "w", encoding="utf-8", newline="\n").write(text); print(f"{seed}: DIFFERENT, see {name}\n  one by one:   {a}\n  side by side: {b}"[:900])
    print(f"{COUNT} cases: {bad} differ; {lanes} are in programs with rounds side by side, {edges} in programs with a middle of its own, {shared} in programs with loops for all cores, {errors} raise an error, {refused} were refused by the compiler")
    sys.exit(bad > 0 or lanes == 0 or edges == 0 or CORES and shared == 0)
