"""gpu_steps_fuzz.py EXE SEED COUNT [FOLDER]     random rules for cells that become 0 or 1 (or up to 3), called again and again with the two arrays exchanged.
Every program compares both arrays on the card with the processor. On a computer without an NVIDIA card this says only something when nvcuda.dll / libcuda.so.1 is
replaced by one that executes PTX."""
import os, random, subprocess, sys, tempfile
exe, seed, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); room = sys.argv[4] if len(sys.argv) > 4 else tempfile.mkdtemp()
R = random.Random(seed)
def index(v, n, d):
    if d == 0: return v
    way = R.randrange(4)
    if way == 0: return f"({v} + {n} + {d}) % {n}" if d < 0 else f"({v} + {d}) % {n}"
    if way == 1: return f"({v} + {d}) % {n}"
    if way == 2 and d == -1: return f"({v} - 1 if {v} > 0 else {n} - 1)"
    if way == 2 and d == 1: return f"({v} + 1 if {v} < {n} - 1 else 0)"
    return f"({v} - {-d} + {n}) % {n}" if d < 0 else f"({v} + {d} + {n}) % {n}"
def cell(r): return f"int(old[{index('y', 'h', R.randint(-r, r))}, {index('x', 'w', R.randint(-r, r))}])"
def number(r, deep):
    k = R.randrange(11 if deep else 3)
    if k < 2: return cell(r)
    if k == 2: return str(R.randint(0, 5))
    a, b = number(r, deep - 1), number(r, deep - 1)
    if k < 6: return f"({a} + {b})"
    if k == 6: return f"({a} - {b})"
    if k == 7: return f"({a} * {R.randint(-3, 5)})"
    if k == 8: return f"{R.choice(['min', 'max'])}({a}, {b})"
    if k == 9: return f"({a} * {a} + {b})" if deep < 2 else f"({a} if {truth(r, 1)} else {b})"
    return f"(({a} + 64) {R.choice(['% 4', '// 2', '% 8', '// 16', '& 5', '>> 1', '% 2'])})"
def truth(r, deep):
    k = R.randrange(7 if deep else 2)
    if k < 4: return f"{number(r, 2 if deep > 1 else 1)} {R.choice(['==', '!=', '<', '<=', '>', '>='])} {R.randint(-2, 9)}"
    if k == 4: return f"({truth(r, deep - 1)} and {truth(r, deep - 1)})"
    if k == 5: return f"({truth(r, deep - 1)} or {truth(r, deep - 1)})"
    return f"not ({truth(r, deep - 1)})"
def body(r, most):
    k = R.randrange(4); t = lambda: truth(r, 2)
    if k == 0: return [f"new[y, x] = u8(1) if {t()} else u8(0)"]
    if k == 1: return [f"n = {R.randint(0, 2)}", f"for dy in range(-{r}, {r + 1}):", f"    for dx in range(-{r}, {r + 1}):", "        if dy == 0 and dx == 0: continue" if R.random() < .5 else "        n += dx * dx", "        n += int(old[(y + dy + h) % h, (x + dx + w) % w])",
                       f"new[y, x] = u8(1) if n == {R.randint(1, 5)} or (n == {R.randint(1, 5)} and old[y, x] == 1) else u8(0)"]
    if k == 2: return [f"if {t()}: new[y, x] = {R.randint(0, most)}", f"elif {t()}: new[y, x] = old[{index('y', 'h', R.randint(-r, r))}, x]", f"else: new[y, x] = {R.randint(0, 1)}"]
    return [f"a = {number(r, 2)}", f"b = {number(r, 1)}", f"if a > b: a = b", f"new[y, x] = u8({t()} != (a == {R.randint(0, 3)}))"]
bad = 0
for i in range(count):
    fs, calls = [], []
    for j in range(8):
        r = R.choice([1, 1, 1, 2]); most = R.choice([1, 1, 3])
        fs.append(f"@gpu\ndef f{j}(old: gpu.Array2[u8], new: gpu.Array2[u8]):\n    h, w = old.shape\n    parallel for y in range(h):\n        for x in range(w):\n" + "\n".join("            " + l for l in body(r, most)))
        for _ in range(3): calls.append(f"look({j}, {R.randint(4, 40)}, {16 * R.randint(1, 7)}, {R.choice([1, 1, 3, 255])}, {[R.randint(1, 23) for _ in range(2)]})")
    text = "import gpu\nimport random\ngpu._all(True)\nrandom.seed(5)\n" + "\n".join(fs) + """
def play(j: int, field: list[list[u8]], counts: list[int]):
    a, b = gpu.array(field), gpu.zeros((len(field), len(field[0])), u8)
    out: list[u8] = []
    for n in counts:
        for k in range(n):
""" + "\n".join(f"            {'if' if j == 0 else 'elif'} j == {j}: f{j}(a, b)" for j in range(8)) + """
            a, b = b, a
        out += a.ravel() + b.ravel()
    return out
def look(j: int, h: int, w: int, most: int, counts: list[int]):
    field = [[u8(random.randint(0, most)) for x in range(w)] for y in range(h)]
    gpu.use(True)
    p = play(j, field, counts)
    gpu.use(False)
    q = play(j, field, counts)
    if p != q: print(f"WRONG f{j} {h} x {w} most {most} {counts}")
""" + "\n".join(calls) + "\nprint('done')\n"
    f = os.path.join(room, f"steps_{seed}_{i}.cyp"); open(f, "w", newline="\n").write(text)
    r = subprocess.run([exe, "run", f], capture_output=True, text=True, timeout=600)
    fine = r.returncode == 0 and r.stdout.strip() == "done"; bad += not fine
    if not fine: print(f, (r.stdout + r.stderr)[-700:], flush=True)
print(f"{count} programs, {bad} wrong")
