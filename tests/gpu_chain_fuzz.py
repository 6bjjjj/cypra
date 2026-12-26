"""gpu_chain_fuzz.py CYPRA [-n PROGRAMS] [-s SEED] [--fake FOLDER]
Random expressions of whole arrays on the graphics card (compiler/src/check/fuse_card.rs). Every program is built twice, as it is and with CYPRA_GPU_CHAIN=off, and runs on the
processor: both must print the same, numbers to the last bit, errors and what is left of the arrays after them. The loop that one writes for the expression must give the
same, too, on the processor and, with --fake, on a card that is not there (a folder with a driver nvcuda.dll or libcuda.so.1 that executes PTX)."""
import argparse, os, random, subprocess, sys, tempfile

HEAD = '''import gpu
import math
gpu._all(True)
N = 60
def bits(v) -> str: return repr(v)
def f32s(seed: int, lo: f32, hi: f32) -> gpu.Array[f32]:
    rng = gpu.Random(seed)
    return gpu.array([rng.uniform(lo, hi) for i in range(N)])
def make() -> tuple[gpu.Array[f32], gpu.Array[f32], gpu.Array[f32], gpu.Array[f32]]:
    z = f32s(4, -2, 2)
    z[41] = 0
    return (f32s(1, -3, 3), f32s(2, 0.5, 4), f32s(3, -1, 1), z)
def whole(seed: int, hi: int) -> gpu.Array[i32]:
    rng = gpu.Random(seed)
    return gpu.array([i32(rng.integers(-hi, hi)) for i in range(N)])
short = gpu.array([f32(1), 2])
c1, c2 = f32(0.3), 1.7
'''
class Maker:
    def __init__(s, rng): s.r = rng
    # an expression of arrays and the same for one element
    def tree(s, depth, safe=True, plain=False):
        r = s.r
        if depth == 0 or r.random() < 0.12:
            a = r.choice("abc" + ("" if safe else "z")); return a, f"{a}[i]"
        k = r.random()
        if k < 0.5:
            o = r.choice("+-*" + ("" if safe else "/")); (a, x), (b, y) = s.tree(depth - 1, safe, plain), s.tree(depth - 1, safe, plain); return f"({a} {o} {b})", f"({x} {o} {y})"
        if k < 0.75:
            a, x = s.tree(depth - 1, safe, plain); n = r.choice(["2.0", "0.25", "3", "c1", "c2"]); m = n if n not in ("c1", "c2") else f"f32({n})"; o = r.choice("+-*/")
            if r.random() < 0.4 and o != "/": return f"({n} {o} {a})", f"({m} {o} {x})"
            return f"({a} {o} {n})", f"({x} {o} {m})"
        a, x = s.tree(depth - 1, safe, plain); f = r.choice(["-", "abs", "**"] + ([] if plain else ["gpu.sqrt", "gpu.exp", "gpu.sin", "map"]))
        if f == "-": return f"(-{a})", f"(-{x})"
        if f == "**": return f"({a} ** 2)", f"(({x}) ** 2)"
        if f == "map": return f"gpu.map(lambda v: v * 0.5 if v > c1 else v - 1, {a})", f"half({x})"
        return f"{f}({a})", f"{f}({x})"
def program(seed, plain):
    r = random.Random(seed); m = Maker(r); loops, body = [], []
    if not plain: loops.append("def half(v: f32) -> f32: return v * 0.5 if v > c1 else v - 1")
    for k in range(14):
        safe = plain or r.random() < 0.7
        e, x = m.tree(r.randint(2, 4), safe, plain); way = r.random(); names = "a, b, c, z"; ps = "a: gpu.Array[f32], b: gpu.Array[f32], c: gpu.Array[f32], z: gpu.Array[f32]"
        n = r.random()
        if n < 0.08 and not plain: e = f"({e} + short)"; x = None
        if way < 0.45:
            body.append(f"    r = {e}\n    print({k}, bits(r.tolist()))")
            if x: loops.append(f"@gpu\ndef loop{k}({ps}, r: gpu.Array[f32]):\n    parallel for i in range(N): r[i] = {x}"); body.append(f"    q = gpu.zeros(N)\n    loop{k}({names}, q)\n    same({k}, r.tolist(), q.tolist())")
        elif way < 0.7:
            f = r.choice(["sum", "mean", "min", "max"]); body.append(f"    s = ({e}).{f}()\n    print({k}, bits(s))")
            if x and f == "sum": loops.append(f"@gpu\ndef loop{k}({ps}) -> f32:\n    s = f32(0)\n    parallel for i in range(N): s += {x}\n    return s"); body.append(f"    same({k}, [s], [loop{k}({names})])")
        elif way < 0.9:
            t, o = r.choice("abc"), r.choice("+-*" + ("" if safe else "/")); body.append(f"    t = {t}.copy()\n    try:\n        t {o}= {e}\n        gpu.sync()\n    except Exception as x: print(type(x).__name__, x)\n    print({k}, bits(t.tolist()))")
            if x and safe: loops.append(f"@gpu(races=True)\ndef loop{k}({ps}, r: gpu.Array[f32]):\n    parallel for i in range(N): r[i] = r[i] {o} {x}"); body.append(f"    q = {t}.copy()\n    loop{k}({names}, q)\n    same({k}, t.tolist(), q.tolist())")
        else:
            hi = r.choice([50, 40000]); o1, o2 = r.choice("+-*"), r.choice("+-*"); body.append(f"    p, q = whole({k}, {hi}), whole({k + 50}, {hi})\n    print({k}, bits(((p {o1} q) {o2} p * 3).tolist()), bits((p {o1} q * 2).sum()))")
    out = HEAD + "\n".join(loops) + "\ndef same(k: int, a: list[f32], b: list[f32]):\n    for i in range(len(a)): assert a[i] == b[i] or (a[i] != a[i] and b[i] != b[i]), f\"{k}: element {i}: {a[i]} and {b[i]}\"\n"
    # every part can fail by itself
    parts = []
    for b in body:
        if b.startswith(("    q = ", "    same(")): parts[-1] += "\n" + b
        else: parts.append(b)
    for k, b in enumerate(parts): out += f"def part{k}(a: gpu.Array[f32], b: gpu.Array[f32], c: gpu.Array[f32], z: gpu.Array[f32]):\n{b}\n"
    out += "a, b, c, z = make()\n"
    for k in range(len(parts)): out += f"try:\n    part{k}(a, b, c, z)\n    gpu.sync()\nexcept Exception as e: print({k}, type(e).__name__, e)\n"
    return out
def run(exe, file, out, env):
    e = dict(os.environ, **env); b = subprocess.run([exe, "build", "--debug", file, "-o", out], capture_output=True, text=True, env=e)
    if b.returncode: return "BUILD\n" + b.stdout + b.stderr
    p = subprocess.run([out], capture_output=True, text=True, env=e); return p.stdout + (p.stderr if p.returncode else "")
def main():
    p = argparse.ArgumentParser(); p.add_argument("cypra"); p.add_argument("-n", type=int, default=20); p.add_argument("-s", type=int, default=1); p.add_argument("--fake"); a = p.parse_args(); bad = 0
    d = tempfile.mkdtemp(prefix="chain"); loops = 0
    for seed in range(a.s, a.s + a.n):
        f = os.path.join(d, f"p{seed}.cyp"); open(f, "w").write(program(seed, False)); exe = lambda n: os.path.join(d, f"p{seed}{n}.exe")
        on, off = run(a.cypra, f, exe("on"), {"CYPRA_GPU": "0"}), run(a.cypra, f, exe("off"), {"CYPRA_GPU": "0", "CYPRA_GPU_CHAIN": "off"})
        if on.startswith("BUILD") or "AssertionError" in on: bad += 1; print(f"seed {seed}: {f}\n{on[:1500]}")
        elif on != off: bad += 1; x = next((p for p in zip(on.splitlines(), off.splitlines()) if p[0] != p[1]), ("", "")); print(f"seed {seed}: {f}\n  one loop:   {x[0][:300]}\n  one by one: {x[1][:300]}")
        if a.fake:
            g = os.path.join(d, f"q{seed}.cyp"); open(g, "w").write(program(seed, True)); t = run(a.cypra, g, exe("fake"), {"PATH": a.fake + os.pathsep + os.environ["PATH"]})      # (loops that it does not know, those with barriers, run on the processor)
            if t.startswith("BUILD") or "AssertionError" in t: bad += 1; print(f"seed {seed}, card: {g}\n{t[-1500:]}")
        for n in ("on", "off", "fake"):
            if os.path.exists(exe(n)): os.remove(exe(n))
    print(f"{a.n} programs, {bad} wrong", flush=True); sys.exit(bad > 0)
main()
