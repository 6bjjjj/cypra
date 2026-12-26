"""Six loops on the card, on all cores and on one core, in Cypra and in C++. Usage: python run.py [--cypra PATH] [--rounds N]
Every program runs N times, one after the other; the smallest time of each loop counts."""
import os, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
def option(name, default):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default
cypra, rounds = option("--cypra", "cypra"), int(option("--rounds", "3"))
out = Path(tempfile.mkdtemp())
ext = ".exe" if os.name == "nt" else ""
run = lambda cmd, env={}: subprocess.run([str(x) for x in cmd], capture_output=True, text=True, env=dict(os.environ, **env), cwd=HERE)
def build(cmd):
    r = run(cmd)
    if r.returncode: sys.exit(r.stdout + r.stderr)
build([cypra, "build", "loops.cyp", "-o", out / f"loops{ext}"])
build(["g++", "-O3", "-march=native", "-static", "loops.cpp", "-o", out / f"one{ext}"])
build(["g++", "-O3", "-march=native", "-fopenmp", "-static", "loops.cpp", "-o", out / f"all{ext}"])
ways = {
    "card": ([out / f"loops{ext}", "card"], {}),
    "Cypra, all cores": ([out / f"loops{ext}", "processor"], {}),
    "C++, all cores": ([out / f"all{ext}"], {}),
    "Cypra, one core": ([out / f"loops{ext}", "processor"], {"CYPRA_THREADS": "1"}),
    "C++, one core": ([out / f"one{ext}"], {}),
}
times, checks = {}, {}
for k in range(rounds):
    for name, (cmd, env) in ways.items():
        r = run(cmd, env)
        if r.returncode: sys.exit(f"{name}: {r.stdout}{r.stderr}")
        for line in r.stdout.splitlines():
            w = line.split()
            if len(w) != 3 or w[0] == "on": continue
            times.setdefault(w[0], {}).setdefault(name, []).append(float(w[1]))
            checks.setdefault(w[0], {})[name] = w[2]
print("| loop | " + " | ".join(ways) + " |\n|---|" + "---|" * len(ways))
for loop, t in times.items():
    print(f"| {loop} | " + " | ".join(f"{min(t[w]):.2f}" if min(t[w]) < 100 else f"{min(t[w]):.0f}" for w in ways) + " |")
for loop, c in checks.items():
    v = [float(x) for x in c.values()]
    if max(v) - min(v) > 0.002 * abs(max(v)): print(f"{loop}: the results differ: {c}")
