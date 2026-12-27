"""random_linear.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER]     loops that mix bits: shift registers, checksums and things that only look like them, compared with CPython

cgen/linear.rs carries out the statements of such a loop with unknown bits and replaces the loop when the result is a sum without carries. These programs are made of shifts, `^`, tests of single
bits, products with a bit, rotations and inner loops in any order, for states of 8 to 64 bits, over bytes and over indices; about every fourth one has a step that is no such sum (an addition with a
carry, a test of two bits, an `&` of two unknown numbers), which has to be left alone. Python says what is right, for lists of 0 to 400 bytes and for several first values. The last line says how
many of the loops were replaced, so that a test which replaces nothing is seen."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

def rounds(r, w, body, pad):
    "body some times, as a for loop or a while loop"
    n = r.choice([2, 4, 8, 8, 8, 8, 16]); k = r.random()
    if k < .6: return [f"{pad}for _ in range({n}):"] + ["    " + x for x in body]
    if k < .75: return [f"{pad}for q in range({n - 1}, -1, -1):"] + ["    " + x for x in body]
    return [f"{pad}k = 0", f"{pad}while k < {n}:"] + ["    " + x for x in body] + [f"{pad}    k += 1"]
def register(r, w, pad, typed):
    "one step of a shift register, written in one of many ways"
    M = (1 << w) - 1; P = r.getrandbits(w) | 1 << w - 1 if r.random() < .8 else r.getrandbits(w); T = 1 << w - 1
    if r.random() < .6:
        return r.choice([
            lambda: [f"{pad}if c & 1: c = (c >> 1) ^ {P}", f"{pad}else: c >>= 1"], lambda: [f"{pad}c = (c >> 1) ^ {P} if c & 1 else c >> 1"], lambda: [f"{pad}low = c & 1", f"{pad}c >>= 1", f"{pad}if low: c ^= {P}"],
            lambda: [f"{pad}c = (c >> 1) ^ ({P} * (c & 1))"], lambda: [f"{pad}c = (c >> 1) ^ " + (f"((0 - (c & 1)) & {P})" if not typed else f"({P} & ({M} * (c & 1)))")], lambda: [f"{pad}if c % 2 == 1:", f"{pad}    c = c // 2", f"{pad}    c = c ^ {P}", f"{pad}else:", f"{pad}    c = c // 2"],
            lambda: [f"{pad}odd = c & 1 != 0", f"{pad}c = c >> 1", f"{pad}if not odd: pass", f"{pad}else: c = {P} ^ c"], lambda: [f"{pad}c = (c >> 1) ^ ({P} if (c & 1) == 1 else 0)"]])()
    return r.choice([
        lambda: [f"{pad}if c & {T}: c = ((c << 1) & {M}) ^ {P}", f"{pad}else: c = (c << 1) & {M}"], lambda: [f"{pad}c = ((c & {M >> 1}) << 1) ^ ({P} if c >= {T} else 0)"], lambda: [f"{pad}top = c >> {w - 1}", f"{pad}c = (c & {M >> 1}) << 1", f"{pad}if top: c ^= {P}"],
        lambda: [f"{pad}c = ((c & {M >> 1}) * 2) ^ ((c >> {w - 1}) * {P})"], lambda: [f"{pad}if c < {T}: c = (c << 1) & {M}", f"{pad}else: c = ((c << 1) & {M}) ^ {P}"]])()
def step(r, w, pad, typed):
    M = (1 << w) - 1; k = r.randint(1, w - 1); s = r.randint(0, min(w, 56) - 8); B = f'u{w}(b)' if typed else 'b'
    return r.choice([lambda: [f"{pad}c ^= c >> {k}"], lambda: [f"{pad}c ^= (c & {M >> k}) << {k}"], lambda: [f"{pad}c = ((c & {M >> k}) << {k}) | (c >> {w - k})"], lambda: [f"{pad}c ^= {B} << {s}"], lambda: [f"{pad}c ^= {B}"], lambda: [f"{pad}c ^= {r.getrandbits(w)}"],
                     lambda: [f"{pad}t = c >> {k}", f"{pad}c ^= t & {r.getrandbits(w)}"], lambda: [f"{pad}if b & {1 << r.randint(0, 7)}: c ^= {r.getrandbits(w)}"], lambda: [f"{pad}c ^= {M}"]])()
def crooked(r, w, pad, typed):
    M = (1 << w) - 1; B = f"u{w}(b)" if typed else "b"
    return r.choice([[f"{pad}c = ((c & {M >> 1}) + ({B} & 127)) & {M}"], [f"{pad}if c & 3: c ^= {r.getrandbits(w)}"], [f"{pad}c ^= c & (c >> 1)"], [f"{pad}c = (c & {M >> 4}) * 9 + ({B} & 7)"], [f"{pad}if c & 1 and b & 1: c ^= {r.getrandbits(w)}"], [f"{pad}if c > {B}: c ^= 1"], [f"{pad}c = max(c >> 1, {B})"]])
def narrow(line, w):
    "u8 and u16 become int in shifts and products: the result is converted back"
    m = re.match(r"(\s*(?:if [^:]*: |else: )?)(c|low|top|t) (\^?=) (.*)$", line)
    return f"{m[1]}{m[2]} {m[3]} u{w}({m[4]})" if m and w < 32 else line
def program(seed):
    r = random.Random(f"linear {seed}"); out = []; runs = []
    for f in range(4):
        w = r.choice([8, 16, 16, 24, 32, 32, 32, 64]); typed = r.random() < .5 and w != 24; pad = " " * 8; body = []; M = (1 << w) - 1
        if w == 64 and not typed: w, M = 48, (1 << 48) - 1
        B = f"u{w}(b)" if typed else "b"; enter = f"{pad}c ^= {B} << {w - 8}" if r.random() < .4 else f"{pad}c ^= {B}"
        if r.random() < .7: body = [enter] + rounds(r, w, register(r, w, pad, typed), pad)
        else:
            for _ in range(r.randint(2, 6)): body += r.choice([step, step, step, register])(r, w, pad, typed)
            if r.random() < .4: body = rounds(r, w, body, pad) if r.random() < .5 else body + rounds(r, w, register(r, w, pad, typed), pad)
        if r.random() < .25: body.insert(r.choice([0, len(body)]), None); body = [y for x in body for y in (crooked(r, w, pad, typed) if x is None else [x])]
        if typed: body = [narrow(x, w) for x in body]
        if r.random() < .3: body.insert(r.choice([0, len(body)]), f"{pad}n += {r.choice([1, 1, 3])}")
        head = r.choice([["    for b in data:"], ["    for b in data:"], ["    for i in range(len(data)):", "        b = data[i]"], ["    for i in range(first, len(data)):", "        b = data[i]"]])
        kind = f": u{w}" if typed else ""
        out += [f"def f{f}(data: list[u8], start: int, first: int) -> str:", f"    c{kind} = start" if not typed else f"    c{kind} = u{w}(start)", "    n = k = 0"] + ([f"    b: u8 = 0"] + [f"    {x}: u{w} = 0" for x in ("low", "top", "t")] if typed else ["    b = low = top = t = 0"]) + [x for x in head] + body + ["    return f'{c} {n} {b} {k}'"]
        V = min(w, 63); runs += [f"for s in {[0, 1, (1 << V) - 1, r.getrandbits(V), r.getrandbits(V)]}:", f"    for size in {[0, 1, 2, r.randint(3, 40), r.randint(30, 100), r.randint(100, 400)]}:", f"        print({f}, size, f{f}(bytes_of(size), s, {r.choice([0, 0, 1, 5])}))"]
    return "\n".join(["def bytes_of(n: int) -> list[u8]: return [u8((k * k * 7 + k * 31 + 5) % 256) for k in range(n)]"] + out + runs) + "\n"
SHIM = "u8 = u16 = u32 = u64 = int\n"

def main():
    a = sys.argv[1:]
    def option(name, default):
        if name not in a: return default
        i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep = int(option("-j", 4)), option("--keep", None)
    if len(a) < 3: sys.exit(__doc__)
    cypra = str(Path(a[0]).resolve()); keep = Path(keep) if keep else None; bad = done = loops = 0
    if keep: keep.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rlin", ignore_cleanup_errors=True) as d:
        def one(seed):
            t = program(seed); f = Path(d) / f"p{seed}.cyp"; f.write_text(t, encoding="utf-8"); (f.with_suffix(".py")).write_text(SHIM + t, encoding="utf-8")
            run = lambda c: subprocess.run(c, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600, stdin=subprocess.DEVNULL, env=dict(os.environ, CYPRA_CACHE=str(Path(d) / "cache")))
            want = run([sys.executable, str(f.with_suffix(".py"))])
            if want.returncode: return seed, t, "CPython: " + want.stderr[-200:], 0
            c = run([cypra, "build", "--emit-c", str(f)]).stdout; found = len(re.findall(r"= \(\w+\)(?:bg_crc|bg_turn)\(|const u8\* e\d+ = ", c)); exe = str(f.with_suffix(".exe")); b = run([cypra, "build", str(f), "-o", exe])
            if b.returncode: return seed, t, "refused: " + (b.stdout + b.stderr)[-500:], found
            got = run([exe]); w, g = want.stdout.splitlines(), got.stdout.splitlines(); i = next((i for i in range(max(len(w), len(g))) if w[i:i + 1] != g[i:i + 1]), None); os.unlink(exe)
            return seed, t, "" if i is None and not got.returncode else f"exit {got.returncode}, line {i}\n  python {w[i:i + 1] if i is not None else ''}\n  here   {g[i:i + 1] if i is not None else ''} {got.stderr[-200:]}", found
        with cf.ThreadPoolExecutor(jobs) as pool:
            for f in cf.as_completed([pool.submit(one, s) for s in range(int(a[1]), int(a[1]) + int(a[2]))]):
                seed, t, what, found = f.result(); done += 1; loops += found; bad += bool(what)
                if what: print(f"{seed}: {what}", flush=True)
                if what and keep: (keep / f"p{seed}.cyp").write_text(t, encoding="utf-8")
    print(f"{done} programs with {done * 4} loops, {loops} of them replaced; {bad} differ"); sys.exit(bad > 0)
if __name__ == "__main__": main()
