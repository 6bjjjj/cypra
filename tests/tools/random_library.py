#!/usr/bin/env python3
"""The library against CPython with random input, much of it broken, cut off or extreme.
usage: random_library.py [path to cypra] [-k part of a name] [-s first seed] [-r rounds] [-n cases per round] [-v] [-w file]     (needs CPython 3.12, whose answers count)

library/NAME.py makes the cases: cases(R, n) gives lines of fields that are separated by tabs. library/NAME.cyp reads them from a file and prints one line for each; it runs in both
languages. So a program is compiled once, and every seed asks new questions. known(case, python, cypra) in NAME.py names the rule when a difference is intended, else None.
WAYS there: environments in which our program has to print the same, too, such as {"CYPRA_CPU": "basic"} for the oldest processors."""
import importlib.util, os, pathlib, random, subprocess, sys, tempfile
from collections import Counter

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
a = sys.argv[1:]
def option(name, default):
    if name in a: i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    return default
keep = option("-w", "")          # gets the cases that differ, one per line: they can be given to library/NAME.cyp again
part, seed, rounds, count = option("-k", ""), int(option("-s", "1")), int(option("-r", "3")), int(option("-n", "2000"))
verbose = "-v" in a
if verbose: a.remove("-v")
cypra = os.path.abspath(a[0] if a else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), NO_COLOR="1", PYTHONIOENCODING="utf-8", PYTHONUTF8="1", TZ="UTC", CYPRA_THREADS="2")
bad = 0
for f in sorted((HERE / "library").glob("*.py")):
    if part not in f.stem: continue
    spec = importlib.util.spec_from_file_location(f.stem, f); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    with tempfile.TemporaryDirectory() as t:
        t = pathlib.Path(t); prog = f.with_suffix(".cyp"); exe = t / ("p.exe" if os.name == "nt" else "p")
        p = subprocess.run([cypra, "build", str(prog), "-o", str(exe)], capture_output=True, encoding="utf-8", errors="replace", env=env, cwd=t)
        if p.returncode: print(f"{f.stem}: does not compile\n{(p.stdout + p.stderr)[-1500:]}"); bad += 1; continue
        total, wrong, rules = 0, 0, Counter()
        for s in range(seed, seed + rounds):
            lines = list(m.cases(random.Random(s), count)); (t / "cases").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
            out = []
            for cmd in ([sys.executable, "-X", "utf8", str(prog)], [str(exe)]):
                try: p = subprocess.run([*cmd, str(t / "cases")], capture_output=True, env=env, cwd=t, timeout=600)
                except subprocess.TimeoutExpired: print(f"{f.stem}: seed {s}: {cmd[0]} does not end"); bad += 1; out.append([]); continue
                x = p.stdout.decode("utf-8", "replace").replace("\r\n", "\n").split("\n"); out.append(x)
                if p.returncode: print(f"{f.stem}: seed {s}: {pathlib.Path(cmd[0]).name} ended with {p.returncode} behind case {len(x) - 1}: {lines[min(len(x) - 1, len(lines) - 1)][:300]!r}\n{p.stderr.decode('utf-8', 'replace')[-500:]}"); bad += 1
            for way in getattr(m, "WAYS", []):
                x = subprocess.run([str(exe), str(t / "cases")], capture_output=True, env=dict(env, **way), cwd=t, timeout=600).stdout.decode("utf-8", "replace").replace("\r\n", "\n").split("\n")
                other = [i for i in range(max(len(x), len(out[1]))) if x[i:i + 1] != out[1][i:i + 1]]
                if other: print(f"{f.stem}: seed {s}: {way}: {len(other)} lines are different, the first: {lines[min(other[0], len(lines) - 1)][:300]}"); bad += len(other)
            for case, x, y in zip(lines, *out):
                total += 1
                if x == y: continue
                rule = m.known(case, x, y) if hasattr(m, "known") else None
                if rule: rules[rule] += 1; continue
                wrong += 1
                if keep: open(keep, "a", encoding="utf-8", newline="\n").write(case + "\n")
                if wrong <= (40 if verbose else 4): print(f"{f.stem}: seed {s}: {case[:400]}\n    python {x[:400]}\n    cypra   {y[:400]}")
        bad += wrong
        print(f"{f.stem}: {total} cases, {wrong} different" + "".join(f"\n    {n} times the rule: {r}" for r, n in rules.items()), flush=True)
print("no difference" if not bad else f"{bad} differences")
sys.exit(bad > 0)
