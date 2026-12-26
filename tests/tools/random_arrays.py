"""random_arrays.py CYPRA FROM TO [EXPRESSIONS] [-j JOBS]     random expressions of arrays: one loop, CYPRA_FUSE=off and NumPy have to give the same bits,
the same order in memory and the same errors. Broadcasting, views in every direction, places that overlap, names for the same array, mixed types."""
import os, random, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
HEAD = '''import numpy as np
import zlib
def show(k: int, a):
    b = np.where(a != a, 12345.5, a)
    print(k, a.shape, a.strides, a.dtype, zlib.crc32(b.tobytes()), int((a != a).sum()))
def num(k: int) -> float: return k * 0.37 - 1.0
def main():
'''
def program(r):
    n, m, l = r.choice([1, 2, 3, 17, 40, 300, 1300]), r.choice([1, 2, 5, 33, 70, 520]), r.choice([1, 3, 4, 9])
    t = r.choice(["float", "float", "float", "np.float32"])
    cast = "" if t == "float" else ".astype(np.float32)"
    s = f"    n, m, l = {n}, {m}, {l}\n"
    s += f"    base = (np.arange((n + 4) * (m + 4)) * 7919 % 1009 / 101.0 - 4.0){cast}\n"
    # arrays of the shapes (n, m), (n, 1), (1, m), (m,), views of each kind, and three dimensions
    s += "    a = base[:n * m].reshape(n, m)\n    b = base[3:3 + n * m].reshape(n, m) * 1.5\n    big = base.reshape(n + 4, m + 4)\n    c = big[2:n + 2, 1:m + 1]\n    d = big[n - 1::-1, :m] if False else big[:n, m - 1::-1] if False else big[4:, 4:]\n"
    s += "    e = base[:n * 2:2].reshape(n, 1)\n    f = base[5:5 + m]\n    g = base[:m][::-1]\n    h = base[1:1 + m].reshape(1, m)\n    o = base[:m * n].reshape(m, n).T\n    q = big[:n, 2:3]\n"
    s += "    u = base[:n * l].reshape(n, 1, l)\n    v = base[2:2 + m * l].reshape(1, m, l) if m * l + 2 <= (n + 4) * (m + 4) else (np.arange(m * l) / 7.0)" + cast + ".reshape(1, m, l)\n    w = base[:l]\n    x = base[:n * m].reshape(n, m, 1)\n    k, j = 3, -2\n"
    two, three = ["a", "b", "c", "d", "e", "f", "g", "h", "q"] + (["o"] if r.random() < .5 else []), ["u", "v", "w", "x", "x"]
    if r.random() < .4:
        s += "    y = np.arange(n * m).reshape(n, m) * 7919 % 1009 - 500\n    z = np.arange(m) - 3\n"
        two += ["y", "z", "y"]
    numbers = ["2.0", "0.5", "k", "j", "3", "-1.25", "0.0", "num(k)", "(1.0 / k)", "True", "1e300" if t == "float" else "1e30", "k * 0.5"]
    def ex(depth, leaves):
        z = r.random()
        if depth == 0 or z < .12: return r.choice(leaves) if r.random() < .75 else r.choice(numbers)
        if z < .2: return f"-{ex(depth - 1, leaves) if r.random() < .5 else r.choice(leaves)}" if r.random() < .5 else f"-({ex(depth - 1, leaves)})"
        if z < .3: return r.choice(["np.sqrt(np.abs({}))", "np.abs({})", "({}) ** 2", "np.floor({})", "np.square({})", "np.sqrt({})"]).format(some(depth - 1, leaves))
        if z < .36: return f"{r.choice(['np.maximum', 'np.minimum'])}({ex(depth - 1, leaves)}, {some(depth - 1, leaves)})"
        return f"({ex(depth - 1, leaves)} {r.choice('+-*/+-*' if r.random() < .93 else '%')} {ex(depth - 1, leaves)})"
    # an expression that is an array for sure
    def some(depth, leaves): return f"{ex(depth, leaves)} {r.choice('+-*/')} {r.choice([y for y in leaves if y not in 'ew'])}"
    wrapped = r.random() < .4       # the other programs show what the compiler does without `try`
    def place(like):                # a part of the array t with as many dimensions, and one of the same shape that may overlap it
        return r.choice([("1:, :", ":-1, :"), (":-1, :", "1:, :"), (":, 1:", ":, :-1"), (":, :-1", ":, 1:"), ("::-1, :", ":, :"), (":, ::-1", ":, :"), (":, :", "::-1, ::-1"), ("1:-1, 1:-1", ":-2, 1:-1"), ("1:-1, 1:-1", "2:, 2:"), ("1:-1, 1:-1", "1:-1, 1:-1"), ("::2, :", "::2, :"), (":, 2:", ":, :-2")])
    for i in range(N):
        leaves = three if r.random() < .3 else two
        x = f"{ex(r.choice([1, 2, 2, 3, 3, 4]), leaves)} {r.choice('+-*/')} {r.choice([y for y in leaves if y not in 'ew'])}"
        how = r.random(); v = f"r{i}"
        if how < .06: p = f"show({i}, np.asarray(({x}).sum(axis=-1) * 1.0))\n"
        elif how < .1: p = f"{v} = {x}\nprint({i}, float(({v} * {v} + {v}).sum()))\n"
        elif how < .13: p = f"{v} = {x}\ns{v} = {v} * 0.5 - {v}\nshow({i}, s{v})\n"
        elif how < .2: p = f"print({i}, float(({x}).sum()))\n"
        elif how < .25: p = f"print({i}, float(({x}).mean()), float(np.sum({x})))\n"
        elif how < .42 and leaves is two:
            p = f"t{i} = {r.choice(['a', 'b', 'c'])} * 1.0\n" + (f"s{i} = t{i}\n" if r.random() < .3 else "") + f"t{i} {r.choice('+-*/')}= {x}\nshow({i}, t{i})\n"
        elif how < .6:
            # places that overlap what is read, under one or two names
            t1, o = place(0); other = f"s{i}" if r.random() < .3 else f"t{i}"; o2 = r.choice([o, o, t1]); op = r.choice(["", "", "+", "-", "*"])
            p = f"t{i} = {r.choice(['a', 'b', 'c'])} * 1.0\ns{i} = t{i}\nt{i}[{t1}] {op}= {other}[{o}] * {r.choice(numbers[:6])} {r.choice('+-*')} {r.choice([f'{other}[{o2}]', '1.0', 'k'])}\nshow({i}, t{i})\nshow({i}, s{i})\n"
        elif how < .66: p = f"show({i}, {r.choice(['a', 'b', 'f', 'e'])} {r.choice('+-*/')} {r.choice(['v', 'x', 'big', 'base', 'w'])} * 2.0 - {r.choice(['a', 'big', 'u'])})\n"
        elif how < .7: p = f"show({i}, np.maximum({x}, {r.choice(leaves)}) - np.minimum({r.choice(leaves)} * 1.0, {r.choice(numbers[:6])}))\n"
        else: p = f"show({i}, {x})\n"
        lines = p.rstrip("\n").split("\n")
        if wrapped or how >= .6 and how < .66 or ":" in p: s += "    try:\n" + "".join(f"        {l}\n" for l in lines) + f"    except (ValueError, TypeError, OverflowError) as err: print({i}, type(err).__name__, err)\n"
        else: s += "".join(f"    {l}\n" for l in lines)
    return HEAD + s + "main()\n"
def run(cypra, seed):
    r = random.Random(seed); src = program(r); said = []; bad = 0
    with tempfile.TemporaryDirectory() as d:
        open(d + "/fz.py", "w").write(src); open(d + "/fz.cyp", "w").write(src)
        want = subprocess.run([sys.executable, "-W", "ignore", "fz.py"], capture_output=True, text=True, cwd=d); out = {"numpy": want.stdout.splitlines()}
        if want.returncode: return 0, 0, 0, []      # plain numbers divided by zero
        for mode in ("on", "off"):
            env = dict(os.environ, CYPRA_THREADS=str(seed % 3 + 1)); env.pop("CYPRA_FUSE", None)
            if mode == "off": env["CYPRA_FUSE"] = "off"
            exe = f"{d}/{mode}.exe"; b = subprocess.run([cypra, "build", "fz.cyp", "-o", exe], capture_output=True, text=True, errors="replace", env=env, cwd=d)
            if b.returncode: return 0, 0, 1, [f"seed {seed}: refused: " + "\n".join((b.stdout + b.stderr).splitlines()[:9])]
            for stress in ([""] if mode == "off" or seed % 4 else ["", "4096"]):
                p = subprocess.run([exe], capture_output=True, text=True, errors="replace", env=dict(env, **({"CY_GC_STRESS": stress} if stress else {})), timeout=600); o = p.stdout.splitlines()
                if p.returncode: o.append("ENDED " + p.stderr[-300:])
                if stress and o != out["on"]: bad += 1; said.append(f"seed {seed}: other results with CY_GC_STRESS")
                elif not stress: out[mode] = o
    w = out["numpy"]; lines = src.split("\n")
    for k in range(max(map(len, out.values()))):
        g = [x[k] if k < len(x) else "<end>" for x in (out["on"], out["off"], w)]
        if len(set(g)) > 1:
            bad += 1; said.append(f"seed {seed} {[q.strip() for q in lines if f'({(g[2] if g[2] != chr(60) + chr(101) else g[0]).split()[0]}, ' in q][:2]}\n   one loop {g[0][:200]}\n   off      {g[1][:200]}\n   numpy    {g[2][:200]}")
    return len(w), bad, 0, said
def main():
    global N
    v = sys.argv[1:]; J = 1
    if "-j" in v: k = v.index("-j"); J = int(v[k + 1]); del v[k:k + 2]
    if len(v) < 3: sys.exit(__doc__)
    cypra = os.path.abspath(v[0]); N = int(v[3]) if len(v) > 3 else 25; total = [0, 0, 0]; told = 0
    with ThreadPoolExecutor(J) as ex:
        for *n, said in ex.map(lambda s: run(cypra, s), range(int(v[1]), int(v[2]))):
            total = [a + b for a, b in zip(total, n)]
            for s in said:
                told += 1
                if told < 25: print(s, flush=True)
    print(f"{total[0]} expressions, different: {total[1]}, programs refused: {total[2]}"); return total[1] + total[2] > 0
if __name__ == "__main__": sys.exit(main())
