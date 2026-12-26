#!/usr/bin/env python3
"""What gcc thinks of our C code: the programs of the tests, compiled as always but with warnings about values that may not be set, places outside of an array, wrong types.
Hints where to look, not faults: gcc cannot see everything that the compiler has proved.

    python tests/tools/c_warnings.py [-b CYPRA] [-j JOBS] [-w off|2] [words]      one line per cause, with the number of programs and the first one"""
import collections, concurrent.futures as cf, os, pathlib, re, subprocess, sys, tempfile, time
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
CYPRA, JOBS, WIDE, OUT = os.path.abspath(take("-b", os.environ.get("CYPRA", str(ROOT / "build/bin/cypra")))), take("-j", 2), take("-w", "2"), take("-o", ""); T = pathlib.Path(tempfile.mkdtemp(prefix="cypra_warn_"))
W = "-Wmaybe-uninitialized -Wuninitialized -Warray-bounds=2 -Wstringop-overflow -Wstringop-overread -Wreturn-type -Wimplicit -Wincompatible-pointer-types -Wint-conversion -Wdangling-pointer -Wuse-after-free -Wfree-nonheap-object -Wrestrict -Wshift-count-overflow -Wshift-count-negative -Wdiv-by-zero -Wreturn-local-addr".split()
os.symlink(ROOT / "std", T / "std"); files = [p for d in ("tests/lang", "tests/std") for p in sorted((ROOT / d).glob("*.cyp")) if not A or any(a in p.name for a in A)]
def one(p):
    env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), NO_COLOR="1", CYPRA_VERSIONS=WIDE); r = subprocess.run([CYPRA, "test" if p.parent.name == "std" else "build", "--emit-c", p.name], cwd=p.parent, env=env, capture_output=True, text=True)
    if r.returncode: return p, "", []
    c = T / f"{p.stem}.c"; c.write_text(r.stdout.split("\n", 1)[1]); g = subprocess.run(["gcc", "-std=gnu17", "-fno-math-errno", "-ffp-contract=off", "-fno-ipa-icf", "-O3", *W, "-I", str(ROOT / "runtime"), "-I", str(T), "-I", str(p.parent), "-c", str(c), "-o", "/dev/null"], capture_output=True, text=True, env=dict(os.environ, LC_ALL="C"))
    return p, r.stdout, re.findall(r"^(\S+?):(\d+):\d+: (?:warning|error): (.*?) \[(-W[\w=+-]+)\]$", g.stderr, re.M)
found = collections.OrderedDict(); start = time.time()
with cf.ThreadPoolExecutor(JOBS) as ex:
    for p, code, ws in ex.map(one, files):
        lines = code.split("\n")[1:]
        for f, n, text, kind in ws:
            own = f.endswith(p.stem + ".c"); src = lines[int(n) - 1].strip() if own and int(n) <= len(lines) else ""
            key = (kind, pathlib.Path(f).name + ":" + n if not own else "program", re.sub(r"\d+", "N", re.sub(r"'[^']*'", "''", text))[:120], re.sub(r"\d+", "N", src)[:80] if own else "")
            v = found.setdefault(key, [set(), p.name, n, text, src]); v[0].add(p.name)
rows = sorted(found.items(), key=lambda x: (x[0][0], -len(x[1][0])))
t = "\n".join(f"{len(v[0]):4} programs  {k[0]}  {k[1]}  {v[3][:160]}  | first {v[1]}:{v[2]} | {v[4][:200]}" for k, v in rows)
if OUT: pathlib.Path(OUT).write_text(t + "\n")
print(t); print(f"{len(files)} programs, {len(rows)} kinds of warnings, {time.time() - start:.0f} s")
