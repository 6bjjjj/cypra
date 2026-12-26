"""Builds every program of the benchmark suite in all five versions and checks each output against expected.txt.

    python bench/suite/build.py                       # all programs; only what changed is rebuilt
    python bench/suite/build.py sieve nbody           # some programs
    python bench/suite/build.py --versions cypra,safe  # some versions (cypra cypra_native ordinary optimized safe)
    python bench/suite/build.py --force               # rebuild even when nothing changed
    python bench/suite/build.py --no-run              # build only, do not run or check
    python bench/suite/build.py --runs 3              # run each executable 3 times and show the median (a hint, not a measurement)
    python bench/suite/build.py --list                # print the build commands and exit

A program lives in bench/suite/NAME/: main.cyp, ordinary.cpp, optimized.cpp, safe.rs, expected.txt (and input files, if any).
The executables are written next to the sources; programs run in their own folder. Compilers run one at a time with lower priority.
Environment: CYPRA (compiler, default: build/bin, then compiler/target/release, then PATH), CYPRA_STD (default: the folder std of this repository; set it to an empty value for the library inside
the compiler), GXX (default g++), RUSTC (default rustc).

Build flags (the same for every program, except the extra flags of optimized.cpp that are recorded in PROGRAMS):
    cypra         CYPRA_STD=<repo>/std cypra build main.cyp -o cypra.exe
    cypra_native  CYPRA_STD=<repo>/std cypra build main.cyp --native -o cypra_native.exe
    ordinary     g++ -O3 -std=c++20 -static ordinary.cpp -o ordinary.exe
    optimized    g++ -O3 -march=native -std=c++20 -static [opt flags] optimized.cpp -o optimized.exe   (pgo: -fprofile-generate, a run, -fprofile-use)
    safe         rustc -C opt-level=3 -C codegen-units=1 -C panic=abort --edition 2021 safe.rs -o safe.exe   (safe.rs must not contain `unsafe`)
Comparisons: cypra against ordinary and safe; cypra_native against optimized.
"""
import json, os, pathlib, re, shutil, statistics, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parent
REPO = ROOT.parent.parent

# One entry for each program.
#   name: folder in bench/suite; opt: extra g++ flags for optimized.cpp (the expert's choice); pgo: profile-guided build of optimized.cpp
#   input: a data file that the folder's gen.py writes (deterministically) when it is missing, before anything is built
# Two programs read the collected works of Shakespeare in one file ("tiny shakespeare", in the public domain)
TEXT = ("words", "gpt_train")
PROGRAMS = [
    {"name": "binary_trees", "opt": []},
    {"name": "sieve", "opt": []},
    {"name": "sort_records", "opt": []},
    {"name": "hash_count", "opt": [], "pgo": True},
    {"name": "graph_bfs", "opt": [], "pgo": True},
    {"name": "chess", "opt": []},  # optimized.cpp = bench/chess/engine.hpp of 19:01 (= build/cppmine/engine_1901.hpp, the one that matches engine.cyp); pgo: no gain
    {"name": "gpt_train", "opt": ["-ffp-contract=fast"], "kernel": True},  # kernel: Cypra's matrix kernel, on all processors unless pinned or CYPRA_THREADS=1; fused multiply-add: 1.4x faster, losses 1e-6 apart, same 4 digits (off: bit-identical)
    {"name": "raytracer", "opt": ["-ffp-contract=off"]},  # no fused multiply-add: the same bytes as the plain versions
    {"name": "vm", "opt": []},  # reads program.txt
    {"name": "list_comprehensions", "opt": []},
    {"name": "dict_of_lists", "opt": []},
    {"name": "string_builder", "opt": []},
    {"name": "matmul", "opt": [], "kernel": True},  # kernel: Cypra replaces the triple loop by its matrix kernel; report the totals with and without
    {"name": "tak", "opt": []},
    {"name": "nbody", "opt": ["-ffp-contract=off"]},  # no fused multiply-add: bit-identical to the plain versions
    {"name": "spectral_norm", "opt": []},
    {"name": "mandelbrot", "opt": ["-ffp-contract=off"]},  # a fused multiply-add would flip pixels on the border
    {"name": "fannkuch_redux", "opt": []},
    {"name": "words", "opt": []},  # reads shakespeare.txt, a copy of bench/train/shakespeare.txt
    {"name": "json_roundtrip", "opt": [], "pgo": True, "input": "input.json"},  # input: made by the folder's gen.py when missing; pgo: 6-10% faster
    {"name": "lexer", "opt": [], "pgo": True, "input": "input.src"},  # pgo: 2-7% faster
    {"name": "csv_stats", "opt": [], "input": "input.csv"},
]

VERSIONS = ["cypra", "cypra_native", "ordinary", "optimized", "safe"]
SOURCE = {"cypra": "main.cyp", "cypra_native": "main.cyp", "ordinary": "ordinary.cpp", "optimized": "optimized.cpp", "safe": "safe.rs"}

PLACES = [REPO / d / ("cypra" + x) for d in ("build/bin", "compiler/target/release") for x in (".exe", "")]
CYPRA = os.environ.get("CYPRA") or next((str(p) for p in PLACES if p.exists()), "cypra")
CYPRA_STD = os.environ.get("CYPRA_STD", str(REPO / "std"))
GXX = os.environ.get("GXX", "g++")
RUSTC = os.environ.get("RUSTC", "rustc")
LOW = {"creationflags": subprocess.BELOW_NORMAL_PRIORITY_CLASS} if os.name == "nt" else {"preexec_fn": lambda: os.nice(10)}


def commands(p: dict, v: str) -> list[list[str]]:
    """The command lines that build version v of program p (several for a profile-guided build)."""
    exe = v + ".exe"
    if v == "cypra": return [[CYPRA, "build", "main.cyp", "-o", exe]]
    if v == "cypra_native": return [[CYPRA, "build", "main.cyp", "--native", "-o", exe]]
    if v == "ordinary": return [[GXX, "-O3", "-std=c++20", "-static", "ordinary.cpp", "-o", exe]]
    if v == "safe": return [[RUSTC, "-C", "opt-level=3", "-C", "codegen-units=1", "-C", "panic=abort", "--edition", "2021", "safe.rs", "-o", exe]]
    base = [GXX, "-O3", "-march=native", "-std=c++20", "-static", *p.get("opt", [])]
    if not p.get("pgo"): return [base + ["optimized.cpp", "-o", exe]]
    # GCC names the profile after the output file, so both builds write optimized.exe; CLEAN removes old profiles first.
    prof = "-fprofile-dir=pgo"
    return [["CLEAN", "pgo"], base + ["-fprofile-generate", "-fprofile-update=single", prof, "optimized.cpp", "-o", exe], ["RUN", exe],
            base + ["-fprofile-use", "-fprofile-correction", prof, "optimized.cpp", "-o", exe]]


def env_for(v: str) -> dict:
    env = dict(os.environ)
    if v.startswith("cypra"):
        if CYPRA_STD: env["CYPRA_STD"] = CYPRA_STD
        else: env.pop("CYPRA_STD", None)
    return env


def strip_rust_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def build(p: dict, v: str, force: bool) -> str | None:
    """Builds one version; returns an error text or None."""
    d = ROOT / p["name"]
    src, exe = d / SOURCE[v], d / (v + ".exe")
    if not src.exists(): return "missing " + SOURCE[v]
    if v == "safe" and re.search(r"\bunsafe\b", strip_rust_comments(src.read_text(encoding="utf-8"))): return "safe.rs uses unsafe"
    cmds = commands(p, v)
    stamp_file = d / ".build_stamps.json"
    try: stamps = json.loads(stamp_file.read_text(encoding="utf-8"))
    except (OSError, ValueError): stamps = {}
    key = json.dumps(cmds) + ("|std=" + CYPRA_STD if v.startswith("cypra") else "")
    newest_input = max([src.stat().st_mtime] + ([os.path.getmtime(CYPRA)] if v.startswith("cypra") and os.path.exists(CYPRA) else []))
    if not force and exe.exists() and stamps.get(v) == key and exe.stat().st_mtime >= newest_input: return None
    for c in cmds:
        if c[0] == "CLEAN":
            shutil.rmtree(d / c[1], ignore_errors=True)
            continue
        if c[0] == "RUN":
            r = subprocess.run([str(d / c[1])], cwd=d, capture_output=True, timeout=300)
        else:
            r = subprocess.run(c, cwd=d, capture_output=True, env=env_for(v), timeout=600, **LOW)
        if r.returncode:
            out = (r.stdout + r.stderr).decode("utf-8", "replace").strip()
            return f"build failed: {' '.join(c)}\n{out[-1500:]}"
    stamps[v] = key
    stamp_file.write_text(json.dumps(stamps, indent=1), encoding="utf-8")
    return None


def normalise(text: str) -> str:
    return "\n".join(line.rstrip() for line in text.replace("\r\n", "\n").strip().split("\n"))


def run(p: dict, v: str, runs: int) -> tuple[str, float | None]:
    d = ROOT / p["name"]
    exp = d / "expected.txt"
    times, out = [], ""
    for _ in range(runs):
        t = time.perf_counter()
        r = subprocess.run([str(d / (v + ".exe"))], cwd=d, capture_output=True, timeout=300)
        times.append(time.perf_counter() - t)
        if r.returncode: return f"exit {r.returncode}: " + r.stderr.decode("utf-8", "replace").strip()[-300:], None
        out = r.stdout.decode("utf-8", "replace")
    if not exp.exists(): return "no expected.txt", statistics.median(times)
    got, want = normalise(out), normalise(exp.read_text(encoding="utf-8"))
    if got != want:
        g, w = got.split("\n"), want.split("\n")
        i = next((i for i in range(max(len(g), len(w))) if i >= len(g) or i >= len(w) or g[i] != w[i]), 0)
        return f"DIFF at line {i + 1}: got {g[i] if i < len(g) else '<end>'!r}, expected {w[i] if i < len(w) else '<end>'!r}", statistics.median(times)
    return "ok", statistics.median(times)


def prepare(p: dict) -> str | None:
    """Writes the input file of a program with its gen.py when it is missing; returns an error text or None."""
    d = ROOT / p["name"]
    if p["name"] in TEXT: shutil.copyfile(ROOT / "shakespeare.txt", d / "shakespeare.txt")
    if not p.get("input") or (d / p["input"]).exists(): return None
    r = subprocess.run([sys.executable, "gen.py"], cwd=d, capture_output=True, timeout=600, **LOW)
    if r.returncode or not (d / p["input"]).exists():
        return f"gen.py failed:\n{(r.stdout + r.stderr).decode('utf-8', 'replace')[-1500:]}"
    return None


def main():
    args = sys.argv[1:]
    def option(name, default):
        if name in args:
            i = args.index(name)
            val = args[i + 1]
            del args[i:i + 2]
            return val
        return default
    versions = option("--versions", ",".join(VERSIONS)).split(",")
    runs = int(option("--runs", "1"))
    force, no_run, listing = "--force" in args, "--no-run" in args, "--list" in args
    names = [a for a in args if not a.startswith("--")]
    unknown = [n for n in names if n not in {p["name"] for p in PROGRAMS}] + [v for v in versions if v not in VERSIONS]
    if unknown: sys.exit(f"unknown program or version: {', '.join(unknown)}")
    progs = [p for p in PROGRAMS if not names or p["name"] in names]
    if listing:
        for p in progs:
            for v in versions:
                for c in commands(p, v): print(f"{p['name']:16} {v:12} {' '.join(c)}")
        return
    failed = 0
    print(f"{'program':16}" + "".join(f"{v:>14}" for v in versions) + "   (seconds: a hint, the machine is shared)")
    for p in progs:
        cells, notes = [], []
        err = prepare(p)
        if err:
            print(f"{p['name']:16}  INPUT\n  {err}", flush=True)
            failed += 1
            continue
        for v in versions:
            err = build(p, v, force)
            if err:
                cells.append("BUILD"); notes.append(f"  {v}: {err}"); failed += 1
                continue
            if no_run:
                cells.append("built"); continue
            status, t = run(p, v, runs)
            if status == "ok": cells.append(f"{t:.3f}")
            else:
                cells.append("FAIL" if t is None else "DIFF"); notes.append(f"  {v}: {status}"); failed += 1
        print(f"{p['name']:16}" + "".join(f"{c:>14}" for c in cells), flush=True)
        for n in notes: print(n, flush=True)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
