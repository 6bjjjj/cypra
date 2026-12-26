"""gpu_again_fuzz.py EXE SEED COUNT [FOLDER]     random loops whose numbers come back after some rounds, or do not (compiler/src/gpu/again.rs).
Every program compares the card with the processor. On a computer without an NVIDIA card the way for these cards is only tested when nvcuda.dll / libcuda.so.1 is
replaced by one that executes PTX."""
import os, random, subprocess, sys, tempfile
exe, seed, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); room = sys.argv[4] if len(sys.argv) > 4 else tempfile.mkdtemp()
R = random.Random(seed)
def value(v, deep=2):
    k = R.randrange(9 if deep else 3)
    if k < 2: return R.choice(v)
    if k == 2: return f"i32({R.randint(0, 9)})"
    a, b = value(v, deep - 1), value(v, deep - 1)
    if k < 5: return f"({a} + {b})"
    if k == 5: return f"({a} * {R.randint(1, 7)} + {R.randint(0, 9)})"
    if k == 6: return f"({a} - {b})"
    if k == 7: return f"{R.choice(['min', 'max'])}({a}, {b})"
    return f"({a} if {b} % 3 == {R.randint(0, 2)} else {b})"
def step(x, v, m):
    k = R.randrange(6)
    if k == 0: return f"{x} = ({x} * {x} + {value(v, 1)}) % {m}"
    if k == 1: return f"{x} = ({x} * {R.randint(2, 9)} + {R.randint(0, 9)}) % {m}"
    if k == 2: return f"{x} = {x} // 2 + {R.randint(0, 9)}"
    return f"{x} = ({value(v)}) % {m}"
def loop(j):
    ints = ["x", "y", "z"][:R.randint(1, 3)]; real = R.random() < .4; flag = R.random() < .2; m = R.choice([7, 16, 50, 211, 1009])
    names = ints + (["q"] if flag else []); pad = "            "; head, body, out = [], [], list(ints)
    for x in ints: head.append(f"{x} = i32(i) % {R.randint(1, 60)}" if R.random() < .8 else f"{x} = i32({R.randint(0, 5)})")
    if real: head.append(f"a, b = f32(i % {R.randint(2, 17)}) / 16, f32({R.randint(0, 3)}) / 8"); out += ["i32(int(a * 16))", "i32(int(b * 16))"]
    if flag: head.append("w = i % 2 == 0"); out.append("(1 if w else 0)")
    for x in ints:
        if R.random() < .15: body.append(f"if {value(ints, 1)} % {R.randint(2, 5)} == 0: " + step(x, ints, m)); 
        else: body.append(step(x, ints, m))
    if real:
        body.append(R.choice([f"a, b = f32(int((a * a - b * b) * 16) % 64) / 16, f32(int(2.0 * a * b * 16) % 64) / 16 + 0.0625", f"a, b = b, f32(int((a + b) * {R.randint(3, 40)}) % 40) / 16", "a = a * 0.5 + 0.25\n" + pad + "b = -b"]))
    if flag: body.append(R.choice(["w = not w", f"w = w != (x % 3 == 1)"]))
    if R.random() < .2: body += [f"t = i32(0)", f"for d in range({R.randint(1, 5)}):", f"    if t > {R.randint(5, 90)}: {R.choice(['break', 'continue'])}", f"    t += x + i32(d)", f"{ints[-1]} = ({ints[-1]} + t) % {m}"]
    R.shuffle(out); out = out[:R.randint(1, len(out))]
    counters = []
    for c in ["k", "l"][:R.randint(0, 2)]:
        by = R.randint(-9, 9); head.append(f"{c} = {R.randint(-50, 50)}"); counters.append(f"{c} += {by}" if by >= 0 else f"{c} -= {-by}"); out.append(f"i32({c})")
    if R.random() < .2: head.append("hits = 0"); body.append(f"if x == {R.randint(0, m)}: hits += 1"); out.append("i32(hits)")
    if R.random() < .1: body.append(f"x = (x + (1 if r == {R.randint(0, 400)} else 0)) % {m}")
    for c in counters: body.insert(len(body) if R.random() < .5 else 0, c)
    leave = f"{R.choice(ints)} == {R.randint(0, m + 20)}" if not real or R.random() < .7 else f"a * a + b * b > {R.randint(1, 20)}"
    way = R.randrange(5); text = []
    if way < 3:
        start = R.choice([0, 0, 0, 5, -40]); less = R.choice(["<", "<", "<="]); head.append(f"r = {start}" if R.random() < .8 else f"r = {start} + i % 9")
        cond = f"r {less} limit" + ("" if R.random() < .1 else f" and not ({leave})"); early = ["if x + 1 == " + str(R.randint(0, m + 20)) + ": break"] if R.random() < .3 else []
        body = early + body if R.random() < .5 else body[:1] + early + body[1:] if early and not body[0].startswith("t =") else early + body
        at = "r += 1"; body = body + [at] if R.random() < .7 or early else [at] + body
        text = [f"while {cond}:"] + ["    " + b for b in "\n".join(body).replace("\n" + pad, "\n").split("\n")]; out.append("i32(r)")
    else:
        head.append("last = -1"); mark = ["last = r"] if R.random() < .6 else []; end = [f"if {leave}: break"] if R.random() < .5 else [f"if {leave}:", "    last = r * 2", "    break"] if R.random() < .7 else []
        body = mark + end + body if R.random() < .7 else body[:1] + mark + body[1:] + end if not body[0].startswith("t =") else body + mark + end
        text = [f"for r in range({R.choice(['', '', '3, ', 'i % 5, '])}limit):"] + ["    " + b for b in "\n".join(body).replace("\n" + pad, "\n").split("\n")]; out.append("i32(last)")
    if R.random() < .15: text = [f"for u in range({R.randint(2, 4)}):"] + ["    " + b for b in text] + [f"    x = (x + 1) % {m}"]
    if way < 3 and text[0].startswith("for u"): text.insert(1, f"    r = i32(0)" if False else "    r = 0")
    fill = "\n".join("        " + l for l in head + text) + "\n" + "\n".join(f"        out[i, {n}] = {v}" for n, v in enumerate(out))
    return f"@gpu\ndef f{j}(out: gpu.Array2[i32], limit: int):\n    n, m = out.shape\n    parallel for i in range(n):\n{fill}", len(out)
bad = 0; LIMITS = [0, 1, 7, 60, 64, 70, 95, 96, 97, 100, 104, 128, 129, 160, 200, 333, 500, 1000, 1001, 1024, 2047, 5000]
for i in range(count):
    fs, calls = [], []
    for j in range(8):
        f, wide = loop(j); fs.append(f)
        for l in R.sample(LIMITS, 5): calls.append(f"look({j}, lambda o: f{j}(o, {l}), {R.randint(1, 90)}, {wide}, {l})")
    text = "import gpu\ngpu._all(True)\n" + "\n".join(fs) + """
def look(j: int, f, n: int, m: int, limit: int):
    v: list[list[i32]] = []
    for on in [True, False]:
        gpu.use(on)
        out = gpu.zeros((n, m), i32)
        try:
            f(out)
            gpu.sync()
            v.append(out.ravel())
        except (OverflowError, ZeroDivisionError) as e: v.append([i32(len(type(e).__name__))])
    if v[0] != v[1]:
        k = 0
        while k < len(v[0]) - 1 and k < len(v[1]) - 1 and v[0][k] == v[1][k]: k += 1
        print("DIFFERENT: f", j, "with", n, "and limit", limit, "at", k // m, k % m, "card", v[0][k], "processor", v[1][k])
""" + "\n".join(calls) + "\nprint('done')\n"
    name = os.path.join(room, f"again_{seed}_{i}.cyp"); open(name, "w", newline="\n").write(text)
    try: r = subprocess.run([exe, "run", name], capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired: print(f"TOO LONG: {name}"); bad += 1; continue
    if r.returncode or "DIFFERENT" in r.stdout or "done" not in r.stdout: bad += 1; print(f"BAD: {name}\n{r.stdout[-600:]}{r.stderr[-900:]}")
    else: os.remove(name)
print(f"{count} programs, {bad} bad")
