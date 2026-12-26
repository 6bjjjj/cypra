"""random_parallel.py CYPRA [FROM TO]     random bodies of loops: `for` in CPython, `for` and `parallel for` in Cypra with 1 and 4 threads give the same
numbers and the same kind of error. A part of a parallel loop is written as an ordinary loop, with its checks in front where that is possible."""
import os, random, subprocess, sys, tempfile
HEAD = '''def ints(n: int, k: int) -> list[int]: return [(i * 7919 + k * 31) % 1009 - 400 for i in range(n)]
def floats(n: int, k: int) -> list[float]: return [((i * 7919 + k * 31) % 1009 - 400) / 8.0 for i in range(n)]
def show(name: str, x: list[int], y: list[float], s: int, t: float): print(name, len(x), x[:6], x[-3:], sum(x), y[:4], y[-2:], round(sum(y) + 0.0, 6), s, round(t, 4))
'''
def index(r, lists):
    n = r.choice(["i", "i", "i", "i + 1", "i - 1", "2 * i", "n - 1 - i", "i // 2", "i % 7", "-1 - i", "k + i", "i * k", "i + k - 1", "0", "p[i] % len(p)", "i & 15", "min(i, 9)", "abs(i - 3)"])
    return f"{r.choice(lists)}[{n}]"
def whole(r, depth):
    if depth == 0 or r.random() < .25: return r.choice([index(r, "pq"), index(r, "pq"), "i", "k", "3", "i * k"])
    return f"({whole(r, depth - 1)} {r.choice(['+', '-', '*', '//', '%', '&', '|', '^', '>>'][:r.choice([3, 3, 9])])} {r.choice([whole(r, depth - 1), str(r.randint(1, 9))])})"
def real(r, depth):
    if depth == 0 or r.random() < .25: return r.choice([index(r, "uv"), index(r, "uv"), "0.5", "float(i)", "c", index(r, "pq")])
    x = f"({real(r, depth - 1)} {r.choice('+-**')} {real(r, depth - 1)})"
    return r.choice([x, x, x, f"abs({x})", f"({x} / 4.0)", f"({x} if {index(r, 'uv')} > c else {real(r, 0)})", f"max({x}, 0.25)"])
def body(r):
    out = []
    if r.random() < .3: out.append(f"w = {whole(r, 1)} % 1000")
    if r.random() < .2: out.append(f"if {r.choice([index(r, 'pq') + ' % 5 == 0', 'i % 3 == 1', 'i > n'])}: continue")
    if r.random() < .85: out.append(f"x[i] = {whole(r, 2)} % 100003{' + w' if out and out[0][0] == 'w' else ''}")
    if r.random() < .8: out.append(f"y[i] = float({real(r, 2)})")
    if r.random() < .3: out.append(f"s += {whole(r, 1)} % 1000")
    if r.random() < .15: out.append(f"for j in range({r.choice(['4', 'i % 5', 'k'])}): {r.choice(['s += p[(i + j) % len(p)]', 'x[i] = x[i] % 1000 + q[(i * j) % len(q)]', 's += j * i'])}")
    if r.random() < .12: out.append(f"if i == {r.randint(0, 60)}: raise ValueError('here')")
    if not any(l.startswith("s +=") or "s += " in l for l in out): out.append("s += 1")
    return out
def program(seed):
    r = random.Random(seed); t = [HEAD]
    for f in range(6):
        b = body(r); n = r.choice([0, 1, 5, 16, 50, 300, 1000]); extra = r.choice([0, 0, 0, 1, 40]); lo = r.choice(["0", "0", "0", "1", "3", "n"]); hi = r.choice(["n", "n", "n", "n - 1", "n + 1", "len(p)"]); twice = r.choice([1, 1, 2, 3])
        for kind in ("for", "PAR for"):
            name = f"f{f}{'p' if kind != 'for' else 's'}"
            t.append(f"def {name}(x: list[int], y: list[float], p: list[int], q: list[int], u: list[float], v: list[float], n: int, k: int, c: float) -> (int, float):\n    s = 0\n    t = 0.0\n    lo = {lo}\n    {kind} i in range(lo, {hi}):\n" + "".join(f"        {l}\n" for l in b) + "    return (s, t)\n")
            t.append(f"def r{name}():\n    n = {n}\n    x, y = [0] * n, [0.0] * n\n    try:\n        s, t = {name}(x, y, ints(n * {twice} + {extra}, 1), ints(n + {extra}, 2), floats(n + {extra}, 3), floats(n * {twice} + {extra}, 4), n, {random.Random(seed * 10 + f).randint(1, 4)}, 2.5)\n        show(\"f{f}\", x, y, s, t)\n    except (IndexError, ZeroDivisionError, ValueError, OverflowError) as e: print(\"f{f}\", type(e).__name__)\nr{name}()\n")
    return "\n".join(t)
def main():
    cypra = os.path.abspath(sys.argv[1]); a, b = (int(v) for v in sys.argv[2:4]) if len(sys.argv) > 3 else (1, 30); bad = loops = errors = refused = 0
    with tempfile.TemporaryDirectory() as d:
        for seed in range(a, b):
            src = program(seed); f = os.path.join(d, "t.cyp"); exe = os.path.join(d, f"t{seed}.exe"); open(f, "w", newline="\n").write(src.replace("PAR for", "parallel for"))
            c = subprocess.run([cypra, "build", f, "-o", exe], capture_output=True, text=True, errors="replace")
            if c.returncode:
                m = c.stdout + c.stderr
                if "data race" in m or "parallel" in m:       # refused with a reason
                    refused += 1
                    if "-v" in sys.argv: print("refused:", [l for l in m.splitlines() if "error" in l][:1])
                    continue
                print("seed", seed, "does not compile:", m[:600]); bad += 1; continue
            want = subprocess.run([sys.executable, "-c", src.replace("PAR for", "for")], capture_output=True, text=True); w = want.stdout.splitlines()
            if want.returncode: print("seed", seed, "CPython:", want.stderr[-300:]); bad += 1; continue
            for n in ("1", "4"):
                g = subprocess.run([exe], capture_output=True, text=True, errors="replace", env=dict(os.environ, CYPRA_THREADS=n)); o = g.stdout.splitlines(); loops += len(w)
                errors += sum("Error" in l for l in w)
                for i in range(max(len(w), len(o))):
                    x, y = (w[i] if i < len(w) else "<end>"), (o[i] if i < len(o) else "<end> " + g.stderr[-300:])
                    if x != y: bad += 1; print(f"seed {seed}, {n} threads, {'parallel' if i % 2 else 'plain'} loop {i // 2}\n   Python {x}\n   Cypra   {y}")
            os.remove(exe)
    print(f"{loops} runs of loops, {errors} of them end with an error, {refused} programs refused, different: {bad}"); return bad > 0
if __name__ == "__main__": sys.exit(main())
