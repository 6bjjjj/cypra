#!/usr/bin/env python3
"""Filters (compiler/src/cgen/blocks.rs: packed four at a time with AVX2): comprehensions and loops that append under a condition, compared with CPython at two levels of
the processor. Lists of all lengths around the sizes of the blocks, numbers that are too large for a block in the middle, several lists in one loop.

    python tests/tools/fuzz_filters.py [CYPRA] [-n PROGRAMS] [-s SEED] [-j JOBS]"""
import os, pathlib, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent)); from limited import run as limited
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
N, SEED, JOBS = take("-n", 60), take("-s", 1), take("-j", 2); CYPRA = os.path.abspath(A[0] if A else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
HEAD = """def ints(n, seed, top):
    out = []
    for i in range(n):
        seed = (seed * 1103515245 + 12345) % 2147483648
        out.append((seed >> 7) % top - top // 3)
    return out
def show(name, v):              # (the sum of no floats is 0 in Python and 0.0 here, which is not what this is about)
    if v: print(name, len(v), v[:3], v[-3:], sum(v[i] * (i % 7 + 1) for i in range(len(v))))
    else: print(name, v)
"""
def value(r, v, f):
    k = r.randrange(7); c = r.choice([1, 2, 3, 7, 10])
    if f: return [v, v, f"{v} * 0.5", f"{v} + {c}.25", f"-{v}", f"{v} * {v}", f"abs({v})"][k]
    return [v, v, f"{v} * {c}", f"{v} + {c}", f"{v} - {c}", f"{v} >> 1", f"{v} & 255"][k]
def test(r, v, f):
    k = r.randrange(8); c = r.choice([0, 1, 5, 100, 900])
    if f: return [f"{v} > {c}.5", f"{v} < {c}.0", f"{v} >= {v} * 0.5", f"{v} != 0.0", f"-{c}.0 < {v} < 300.0", f"{v} > 1.0 or {v} < -2.0", f"not {v} > {c}.0", f"abs({v}) < {c + 1}.0"][k]
    return [f"{v} > {c}", f"{v} % 2 == 0", f"{v} % 2 == 1", f"{v} & 4", f"-{c} < {v} < 500", f"{v} % 3 == 0", f"{v} != {c}", f"{v} < {c} or {v} > 700"][k]
def program(seed):
    r = random.Random(seed); o = [HEAD, "def main():"]; n = lambda: r.choice([0, 1, 3, 4, 5, 15, 16, 17, 127, 128, 129, 131, 511, 512, 513, 640, 641, 1023, 1025, 1152, 1153, 1700, 2500])
    for k in range(r.randint(3, 7)):
        f = r.random() < .5; size = n(); o.append(f"    a{k} = ints({size}, {r.randrange(1 << 20)}, {r.choice([10, 1000, 100000])})")
        if not f and size and r.random() < .3: o.append(f"    a{k}[{r.randrange(size)}] = {r.choice([1 << 40, 1 << 61, -(1 << 62), (1 << 63) - 1])}")
        if f: o.append(f"    a{k} = [x * 0.75 for x in a{k}]")
        m = r.randrange(12); x = f"a{k}"
        if m < 2: o.append(f"    b{k} = [{value(r, 'x', f)} for x in {x} if {test(r, 'x', f)}]")
        elif m == 2: o.append(f"    b{k} = [{r.choice(['i', 'i * 2', value(r, 'x', f) + ' + i'])} for i, x in enumerate({x}) if {test(r, 'x', f)}]")
        elif m == 3: o += [f"    b{k} = []", f"    c{k} = []", "    s = 0", f"    for x in {x}:", f"        if {test(r, 'x', f)}: b{k}.append({value(r, 'x', f)})", f"        {r.choice([f'if {test(r, chr(120), f)}: ', ''])}c{k}.append({value(r, 'x', f)})", "        s += 1", f"    show('c{k}', c{k})", "    print(s)"]
        elif m == 4: o.append(f"    b{k} = [y - x for x, y in zip({x}, {x}[1:]) if y > x]")
        elif m == 5: o += [f"    b{k} = [{r.choice(['1.5' if f else '7'])}]", f"    for i in range(len({x})):", f"        x = {x}[i]", f"        y = {value(r, 'x', f)}", f"        if {test(r, 'y', f)}: b{k}.append(y)", f"    if {x}: print(x, y, i)"]
        elif m == 6: o += [f"    b{k} = [{r.choice(['x % 7', 'x // 10', '(x * 3 + 1) % 1000', '(x - 5) // 3 + x % 100'] if not f else ['x * 0.5'])} for x in {x} if {test(r, 'x', f)}]"]
        elif m == 7: o += [f"    b{k} = [len([x for x in {x} if {test(r, 'x', f)}])]", f"    n = 0", f"    for x in {x}:", f"        if {test(r, 'x', f)}: continue", f"        n += {'1' if f else 'x % 13'}", "    print(n)"]
        elif m == 9: o += [f"    n = 0", f"    for i in range({r.choice([40, 600, 3000])}):", f"        n += (i - {r.choice([0, 7, 500])}) {r.choice(['%', '//'])} {r.choice([3, 7, 10, 97, 1000])} * {r.choice([1, 3])}", f"    b{k} = [n]"]
        elif m == 10: o += [f"    b{k} = []", f"    for i in range({r.choice([17, 300, 2000])}):", f"        if (i - {r.choice([3, 100])}) % {r.choice([3, 5, 12])} {r.choice(['==', '<', '>'])} {r.choice([0, 1, 2])}: b{k}.append(i {r.choice(['* 2', '- 1', '% 7', '// 3'])})"]
        elif m == 8: o += [f"    b{k} = [{'x' if f else r.choice(['x % 3', 'x // 1000', 'x % 99991', 'x % 536870911'])} for x in {x}]"]
        else: o += [f"    b{k} = []", f"    for x in {x}:", f"        if {test(r, 'x', f)}: b{k}.append(x)", f"        else: b{k}.append({value(r, 'x', f)})"]
        o.append(f"    show('b{k}', b{k})")
    return "\n".join(o + ["try: main()", "except OverflowError as e: print('OverflowError')"]) + "\n"
def one(seed):
    text = program(seed); env = dict(os.environ, NO_COLOR="1", CYPRA_STD=os.environ.get("CYPRA_STD", str(ROOT / "std")))
    with tempfile.TemporaryDirectory() as t:
        p = pathlib.Path(t) / "p.py"; p.write_text(text, encoding="utf-8", newline="\n"); want = limited([sys.executable, str(p)], 120)
        got = [(v, limited([CYPRA, "run", str(p)], 120, env=dict(env, CYPRA_CPU=v))) for v in ("v2", "v4")]
        if None in (want, got[0][1], got[1][1]): return seed, "BAD", "does not end in 120 s: " + ("Python" if want is None else "Cypra"), text
        packs = "bg_pack(" in subprocess.run([CYPRA, "build", "--emit-c", str(p)], capture_output=True, text=True, env=env).stdout
    a, b = got[0][1], got[1][1]
    if (a.returncode, a.stdout) != (b.returncode, b.stdout): return seed, "BAD", f"v2 and v4 differ\n{a.stdout[-700:]}{a.stderr[-500:]}\n--- v4\n{b.stdout[-700:]}{b.stderr[-900:]}", text
    if a.stdout != want.stdout and "OverflowError" not in a.stdout: return seed, "PYTHON", f"{want.stdout[-700:]}{want.stderr[-300:]}\n--- cypra\n{a.stdout[-700:]}{a.stderr[-500:]}", text
    return seed, "packed" if packs else "none", "", text
if __name__ == "__main__":
    count = {}; shown = 0
    with ThreadPoolExecutor(JOBS) as ex:
        for seed, kind, note, text in ex.map(one, range(SEED, SEED + N)):
            count[kind] = count.get(kind, 0) + 1
            if kind in ("BAD", "PYTHON"):
                shown += 1; print(f"seed {seed}: {kind} {note if shown < 5 else ''}", flush=True)
                if shown < 3: print(text[len(HEAD):], flush=True)
    print(f"{N} programs: {count}"); sys.exit(1 if count.get("BAD") or count.get("PYTHON") else 0)
