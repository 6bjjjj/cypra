"""random_sums.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER]     tables of values that each come from a row and a column, compared with CPython to the last bit

The compiler puts sums that have nothing to do with one another side by side (cgen/apart.rs, cgen/tables.rs, the kernels behind cgen/rows.rs and cgen/dots.rs). These programs calculate such tables
in many forms: three loops in any order, nested comprehensions, functions, sum(...), rows in variables, append; with any expression of the two elements, several sums, conditions and counters; for
sizes around those of the blocks. Some of them are traps: a row that is used twice, the result in the place of one of the matrices, a row that is too short, a list that is empty. An error has to come
at the same place, with the same numbers stored before. The last line says how many of the loops run side by side or in a kernel."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''def matrix(rows: int, cols: int, seed: int) -> list[list[float]]: return [[((i * 7919 + j * 104729 + seed * 31) % 2003 - 1001) / 37.0 for j in range(cols)] for i in range(rows)]
def code(m: list[list[float]]) -> int:         # (sum() of nothing is the int 0 in Python)
    h = len(m)
    for row in m:
        h = (h * 31 + len(row)) % 1000000007
        for v in row:
            for ch in str(v * 1.0): h = (h * 31 + ord(ch)) % 1000000007
    return h
'''
def expression(r, x, y):
    c = r.choice(["0.5", "1.25", "-3.0", "0.1", "scale"])
    return r.choice([f"{x} * {y}", f"{x} * {y}", f"{x} * {y} * {c}", f"{c} * {x} * {y}", f"{x} - {y}", f"({x} - {y}) * ({x} - {y})", f"abs({x} - {y})", f"{x} * {x} + {y}", f"{x} * {y} / 7.0", f"{x} + {c} * {y}", f"min({x}, {y})", f"max({x}, {y} * {c})",
                     f"{y} * {x}", f"({x} if {x} > {y} else {y})", f"-({x} * {y})", f"{x} * {y} - {x}"])
def reduction(r, x, y, pad):
    "statements in front of the loop, in it, behind it, and the value"
    e = expression(r, x, y)
    return r.choice([
        lambda: (["s = 0.0"], [f"s += {e}"], [], "s"), lambda: (["s = 0.0"], [f"s += {e}"], [], "s"), lambda: (["s = 1.5"], [f"s = s + {e}"], [], "s"), lambda: (["s = 0.0"], [f"s -= {e}"], [], "s * 2.0"),
        lambda: (["s = 0.0"], [f"p = {x} * {y}", "s += p"], [], "s"), lambda: (["s = 0.0", "other = 0.0"], [f"s += {e}", f"other += {expression(r, x, y)}"], [], "s - other"),
        lambda: (["s = 0.0"], [f"if {x} > {y}: s += {x}", f"else: s -= {y}"], [], "s"), lambda: (["s = 0.0"], [f"d = {x} - {y}", "if d > s: s = d"], [], "s"),
        lambda: (["s = 0.0"], [f"s += {e}"], ["if s < 0.0: s = -s"], "s + 1.0"), lambda: (["s = 0.0", "lost = 0.0"], [f"v = {e} - lost", "new = s + v", "lost = (new - s) - v", "s = new"], [], "s")])()
def function(r, name, n):
    zipped = r.random() < .6; head, inner, tail, value = reduction(r, "x" if zipped else "u[k]", "y" if zipped else "w[k]", "")
    loop = r.choice(["for x, y in zip(u, w):", "for y, x in zip(w, u):"]) if zipped else r.choice(["for k in range(len(u)):", "for k in range(len(w)):"])
    return "\n".join([f"def {name}(u: list[float], w: list[float], scale: float) -> float:"] + ["    " + x for x in head] + ["    " + loop] + ["        " + x for x in inner] + ["    " + x for x in tail] + [f"    return {value}"])
def table(r, n):
    "a function that gives the table of a (rows x inner) and b (inner x cols), or of a and the columns t"
    k = r.random(); name = f"table{n}"
    if k < .35:
        how = r.choice(["dot(row, col, 0.5)", "dot(row, col, scale)", "dot(col, row, scale)", f"sum({expression(r, 'x', 'y')} for x, y in zip(row, col))", f"sum([{expression(r, 'x', 'y')} for x, y in zip(row, col)])"]).replace("dot(", f"dot{n}(")
        body = r.choice([[f"return [[{how} for col in t] for row in a]"], ["out: list[list[float]] = []", "for row in a:", "    line: list[float] = []", "    for col in t:", f"        line.append({how})", "    out.append(line)", "return out"],
                         ["out: list[list[float]] = []", f"for row in a: out.append([{how} for col in t])", "return out"], ["out: list[list[float]] = []", "for i in range(len(a)):", "    row = a[i]", f"    out.append([{how} for col in t])", "return out"]])
        return function(r, f"dot{n}", n) + f"\ndef {name}(a: list[list[float]], b: list[list[float]], t: list[list[float]], c: list[list[float]], rows: int, cols: int, inner: int, scale: float) -> list[list[float]]:\n" + "\n".join("    " + x for x in body)
    sig = f"def {name}(a: list[list[float]], b: list[list[float]], t: list[list[float]], c: list[list[float]], rows: int, cols: int, inner: int, scale: float) -> list[list[float]]:"
    x, y = "a[i][k]", r.choice(["b[k][j]", "b[k][j]", "b[k][j]", "t[j][k]"])
    if r.random() < .2:
        # one row of results: c[0] from the rows of a (or of t) and the first row of b
        head, inner, tail, value = reduction(r, r.choice(["a[i][k]", "a[i][k]", "a[k][i]"]), "x[k]", "")
        lines = ["x = b[0]", "y = c[0]", "for i in range(min(rows, cols)):"] + ["    " + z for z in head] + ["    for k in range(min(inner, cols)):"] + ["        " + z for z in inner] + ["    " + z for z in tail] + [f"    y[i] = {value}"]
        return sig + "\n" + "\n".join("    " + z for z in lines) + "\n    return c"
    if k < .75:
        head, inner, tail, value = reduction(r, x, y, ""); count = r.random() < .3
        if r.random() < .3 and "[k][j]" not in " ".join(tail): inner = [z.replace("a[i][k]", "row[k]") for z in inner]; first = ["row = a[i]"]
        else: first = []
        outer = r.random() < .8; store = r.choice([f"c[i][j] = {value}", f"c[i][j] = {value}", f"c[i][j] += {value}"])
        rows = (["for i in range(rows):"] + ["    " + z for z in first] + ["    for j in range(cols):"]) if outer or first else ["for j in range(cols):", "    for i in range(rows):"]
        lines = ["n = 0"] + rows + ["        " + z for z in head] + ["        for k in range(inner):"] + ["            " + z for z in inner] + (["            n += 1"] if count else []) + ["        " + z for z in tail] + [f"        {store}"] + (["c[0][0] += n"] if count else [])
    else:
        loops = r.choice(["ijk", "ikj", "jik", "jki", "kij", "kji"]); limit = {"i": "rows", "j": "cols", "k": "inner"}
        lines = [f"{'    ' * d}for {v} in range({limit[v]}):" for d, v in enumerate(loops)] + [f"            c[i][j] {r.choice(['+=', '+=', '-='])} {expression(r, x, y)}"]
    return sig + "\n" + "\n".join("    " + z for z in lines) + "\n    return c"
def program(seed):
    r = random.Random(f"sums {seed}"); out = [HEAD]; runs = []
    for n in range(5):
        out.append(table(r, n))
        for _ in range(3):
            rows, cols, inner = r.choice([0, 1, 3, 8, 17, 40]), r.choice([1, 3, 8, 9, 31, 32, 33, 40, 64, 70]), r.choice([0, 1, 2, 15, 16, 17, 40, 64, 255, 256, 257, 300])
            if rows * cols * inner > 200000: rows = 3
            trap = r.random(); lines = [f"a = matrix({rows}, {inner}, {r.randint(0, 99)})", f"b = matrix({inner}, {cols}, {r.randint(0, 99)})", "t = [[b[k][j] for k in range(len(b))] for j in range(%d)]" % cols, f"c = matrix({max(rows, 1)}, {cols}, 5)"]
            if trap < .08 and rows > 1: lines.append(f"c[{rows - 1}] = c[0]")
            elif trap < .16 and rows > 1 and inner > 1: lines.append(f"b[{r.randrange(inner)}] = c[{r.randrange(rows)}]")
            elif trap < .22 and rows and inner == cols: lines.append(f"a[{r.randrange(rows)}] = c[{r.randrange(rows)}]")
            elif trap < .28 and rows: lines.append(f"c[{r.randrange(rows)}].pop()")
            elif trap < .34 and inner: lines.append(f"b[{r.randrange(inner)}].pop()")
            elif trap < .40 and rows and inner: lines.append(f"a[{r.randrange(rows)}].pop()")
            elif trap < .46 and inner: lines.append(f"t[{r.randrange(cols)}].pop()")
            elif trap < .50: lines.append("c = b")
            elif trap < .56 and rows: lines.append(f"c[0] = a[{r.randrange(rows)}]")
            elif trap < .60 and inner: lines.append("c[0] = b[0]")
            runs += [f"def run{len(runs)}() -> None:"] + ["    " + z for z in lines] + ["    try:", f"        d = table{n}(a, b, t, c, {rows}, {cols}, {inner}, 0.75)", "        print(code(d), code(c))", "    except IndexError: print('IndexError', code(c), code(a), code(b))"]
    calls = [x.split()[1].split("(")[0] + "()" for x in runs if x.startswith("def ")]
    return "\n".join(out + runs + calls) + "\n"

def main():
    a = sys.argv[1:]
    def option(name, default):
        if name not in a: return default
        i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep = int(option("-j", 4)), option("--keep", None)
    if len(a) < 3: sys.exit(__doc__)
    cypra = str(Path(a[0]).resolve()); keep = Path(keep) if keep else None; bad = done = side = 0
    if keep: keep.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rsum", ignore_cleanup_errors=True) as d:
        def one(seed):
            t = program(seed); f = Path(d) / f"p{seed}.cyp"; f.write_text(t, encoding="utf-8")
            run = lambda c: subprocess.run(c, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900, stdin=subprocess.DEVNULL, env=dict(os.environ, CYPRA_CACHE=str(Path(d) / "cache")))
            want = run([sys.executable, str(f)])
            if want.returncode: return seed, t, "CPython: " + want.stderr[-300:], 0
            c = run([cypra, "build", "--emit-c", str(f)]).stdout; found = len(re.findall(r"bg_side_f64\(p_|cy_dots_f64\(|cy_gemm_rows_f64\(|cy_gemm_f64\(|cy_sums_f64\(|i32 bad_ = 0;", c)); exe = str(f.with_suffix(".exe")); b = run([cypra, "build", str(f), "-o", exe])
            if b.returncode: return seed, t, "refused: " + (b.stdout + b.stderr)[-500:], found
            got = run([exe]); w, g = want.stdout.splitlines(), got.stdout.splitlines(); i = next((i for i in range(max(len(w), len(g))) if w[i:i + 1] != g[i:i + 1]), None); os.unlink(exe)
            return seed, t, "" if i is None and not got.returncode else f"exit {got.returncode}, line {i}\n  python {w[i:i + 1] if i is not None else ''}\n  here   {g[i:i + 1] if i is not None else ''} {got.stderr[-200:]}", found
        with cf.ThreadPoolExecutor(jobs) as pool:
            for f in cf.as_completed([pool.submit(one, s) for s in range(int(a[1]), int(a[1]) + int(a[2]))]):
                seed, t, what, found = f.result(); done += 1; side += found; bad += bool(what)
                if what: print(f"{seed}: {what}", flush=True)
                if what and keep: (keep / f"s{seed}.cyp").write_text(t, encoding="utf-8")
    print(f"{done} programs with {done * 5} tables, {side} places side by side or in a kernel; {bad} differ"); sys.exit(bad > 0)
if __name__ == "__main__": main()
