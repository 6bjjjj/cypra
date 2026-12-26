"""Cypra against CUDA C++ on the card of this computer. Usage: python3 run.py [ROUNDS]
Builds both sides, runs them in turns, compares what they print, and shows the smallest time of each calculation (ms, with the wait for the card)."""
import glob, json, os, re, shutil, subprocess, sys, time
from pathlib import Path
HERE = Path(__file__).resolve().parent; os.chdir(HERE); OUT = HERE / "out"; OUT.mkdir(exist_ok=True); ROUNDS = int(sys.argv[1]) if len(sys.argv) > 1 else 5
found = {}
def sh(cmd, env=None, limit=600):
    try: p = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, errors="replace", env=dict(os.environ, **(env or {})), timeout=limit); return p.returncode, p.stdout, p.stderr
    except FileNotFoundError: return 127, "", f"{cmd[0]} is not here"
    except subprocess.TimeoutExpired: return 124, "", f"longer than {limit} s"
def stop(text): print("\n" + text); finish(1)
def finish(code):
    print("\n---------------- copy from here ----------------\n" + json.dumps(found, separators=(",", ":")) + "\n---------------- to here ----------------"); sys.exit(code)

# ---------------------------------------------------------------- the card
code, text, err = sh(["nvidia-smi", "--query-gpu=name,driver_version,memory.total", "--format=csv,noheader"])
if code: stop("There is no NVIDIA card here. In Colab: Runtime > Change runtime type > T4 GPU > Save, then Runtime > Run all.")
found["card"] = text.strip(); print("card:", found["card"])
nvcc = shutil.which("nvcc") or next(iter(sorted(glob.glob("/usr/local/cuda*/bin/nvcc"))), None)
found["nvcc"] = re.findall(r"release ([\d.]+)", sh([nvcc, "--version"])[1])[:1] if nvcc else None
print("CUDA compiler:", nvcc, found["nvcc"])
libs = {n: sorted(set(sum((glob.glob(f"{d}/{n}*") for d in ("/usr/lib64-nvidia", "/usr/lib/x86_64-linux-gnu", "/usr/lib64", "/usr/local/nvidia/lib64", "/usr/local/cuda/lib64")), []))) for n in ("libEGL_nvidia.so", "libEGL.so.1", "libcuda.so", "libnvidia-ptxjitcompiler.so", "libnvrtc.so", "libGLX_nvidia.so", "libvulkan.so")}
found["libs"] = {k: v[:3] for k, v in libs.items()}

# OpenGL without a screen needs two small things that are often missing on a rented computer: the general libEGL, and the note that NVIDIA's own part exists
if not libs["libEGL.so.1"]:
    print("installing libegl1 ..."); sh(["apt-get", "update", "-qq"]); sh(["apt-get", "install", "-y", "-qq", "libegl1"])
note = Path("/usr/share/glvnd/egl_vendor.d/10_nvidia.json")
if libs["libEGL_nvidia.so"] and not glob.glob("/usr/share/glvnd/egl_vendor.d/*nvidia*") + glob.glob("/etc/glvnd/egl_vendor.d/*nvidia*"):
    try: note.parent.mkdir(parents=True, exist_ok=True); note.write_text(json.dumps({"file_format_version": "1.0.0", "ICD": {"library_path": "libEGL_nvidia.so.0"}}))
    except OSError as e: print("cannot write", note, e)
os.chmod(HERE / "cypra", 0o755); CY = None
code, text, err = sh([HERE / "cypra", "info"]); found["cypra info"] = (text + err).strip(); print(found["cypra info"])

# ---------------------------------------------------------------- building
jobs = {}
if (HERE / "better.cyp").exists():
    code, o, e = sh([HERE / "cypra", "build", "better.cyp", "-o", OUT / "loops_better"])
    if code: print(f"better.cyp does not compile:\n{(o + e)[-900:]}")
for n in ("loops", "more"):
    if nvcc:
        for who, flags in (("cuda", []), ("cuda fast", ["-use_fast_math"])):        # fast: the programmer allows less exact divisions, square roots and tiny numbers
            t = time.time(); code, o, e = sh([nvcc, "-O3", "-std=c++17", *flags, f"{n}.cu", "-o", OUT / f"{n}_{who}", *(["-lcublas"] if n == "more" else [])]); jobs[f"{n} {who}"] = round(time.time() - t, 1)
            if code: print(f"{n}.cu does not compile:\n{(o + e)[-1500:]}"); found[f"{n}.cu"] = (o + e)[-600:]
    t = time.time(); code, o, e = sh([HERE / "cypra", "build", f"{n}.cyp", "-o", OUT / f"{n}_cypra"]); jobs[f"{n} Cypra"] = round(time.time() - t, 1)
    if code: print(f"{n}.cyp does not compile:\n{(o + e)[-1500:]}"); found[f"{n}.cyp"] = (o + e)[-600:]
if nvcc:        # the strongest rival: NVIDIA's own libraries, loops by an expert, everything for exactly this card
    t = time.time(); code, o, e = sh([nvcc, "-O3", "-std=c++17", "-use_fast_math", "-arch=native", "max.cu", "-o", OUT / "max_cuda max", "-lcublas", "-lcusparse"]); jobs["max"] = round(time.time() - t, 1)
    if code: print(f"max.cu does not compile:\n{(o + e)[-2500:]}"); found["max.cu"] = (o + e)[-600:]
found["seconds of building"] = jobs; print("seconds of building:", jobs)

# ---------------------------------------------------------------- running in turns
best, check, notes = {}, {}, {}
SIDES = {"cypra": ("cypra", None), "better": ("better", None), "cuda": ("cuda", None), "cuda fast": ("cuda fast", None), "cuda max": ("cuda max", None)}
for r in range(ROUNDS):
    for n in ("loops", "more", "max"):
        for who in list(SIDES) if r % 2 else list(SIDES)[::-1]:
            exe, env = OUT / f"{n}_{SIDES[who][0]}", SIDES[who][1]
            if not exe.exists() or (n, who) in notes : continue
            code, o, e = sh([exe], env, 300)
            if code: notes[n, who] = (e or o).strip()[-700:]; print(f"{n} with {who} stopped: {notes[n, who]}"); continue
            for l in o.splitlines():
                w = l.split()
                if w[:1] == ["on"]: found.setdefault("runs on", {})[who] = l
                elif len(w) >= 3 and re.fullmatch(r"[\d.]+", w[1]):
                    key = w[0]; best.setdefault(key, {}); best[key][who] = min(best[key].get(who, 1e9), float(w[1])); check.setdefault(key, {})[who] = float(w[2])
                    if len(w) > 3: found.setdefault("ways", {})[key] = " ".join(w[3:])
    print(f"round {r + 1} of {ROUNDS} is done", flush=True)
found["stopped"] = {f"{a} {b}": t for (a, b), t in notes.items()}; found["ms"] = best; found["values"] = check
print("\n" + str(found.get("runs on")))
everything = best
# names that begin with ~ are the time in the middle: what the card keeps up; the others are the quickest time
for kind, best in (("quickest", {k: v for k, v in everything.items() if k[0] != "~"}), ("middle", {k[1:]: v for k, v in everything.items() if k[0] == "~"})):
    if not best: continue
    print(f"\n==== {kind}")
    print(f"\n{'ms':17}" + "".join(f"{w:>14}" for w in SIDES) + f"{'CUDA/Cypra':>12}{'fast/Cypra':>12}{'max/Cypra':>12}   the same result")
    q = {"cuda": [], "cuda fast": [], "cuda max": []}
    for k, v in best.items():
        a, line, same = v.get("cypra"), "", ""
        for w in q:
            if a and w in v: q[w].append(v[w] / a); line += f"{v[w] / a:12.2f}"
            else: line += f"{'-':>12}"
        c = check[k]; x = c.get("cuda"); d = {w: y for w, y in c.items() if x is not None and y != x}
        same = "yes" if not d else "nearly " + str(c) if all(abs(y - x) <= 2e-3 * max(abs(x), abs(y)) for y in d.values()) else "NO " + str(c)
        print(f"{k:17}" + "".join(f"{v[w]:14.3f}" if w in v else f"{'-':>14}" for w in SIDES) + line + "   " + same)
    for w, x in q.items():
        if x:
            m = 1
            for y in x: m *= y ** (1 / len(x))
            print(f"against {w}: Cypra is {m:.2f} times as fast over {len(x)}, faster in {sum(y > 1 for y in x)}"); found[f"mean {w} {kind}"] = round(m, 3)
    # the strongest rival of a row is the smallest number of all CUDA columns: two of them may run the same library, and the card is not always equally fast
    least = {k: min(v[w] for w in q if w in v) / v["cypra"] for k, v in best.items() if "cypra" in v and any(w in v for w in q)}
    for title, x in (("all", least), *((f"without {k}", {a: b for a, b in least.items() if a != k}) for k in [max(least, key=least.get)] if len(least) > 1)):
        m = 1
        for y in x.values(): m *= y ** (1 / len(x))
        print(f"against the best CUDA of each row, {title}: {m:.2f}, faster in {sum(y > 1 for y in x.values())} of {len(x)}"); found[f"mean best {title} {kind}"] = round(m, 3)
print("ways of the strongest rival:", found.get("ways"))
# where Cypra spent its time, and which loops did not go to the card
for n in ("loops", "more"):
    if (OUT / f"{n}_cypra").exists(): code, o, e = sh([OUT / f"{n}_cypra"], {"CYPRA_GPU_PROFILE": "1"}, 300); found[f"profile {n}"] = (e + "\n".join(l for l in o.splitlines() if "  " in l)).strip()[-1800:]

# ---------------------------------------------------------------- the same programs with one of the compiler's steps left out: does it help?
for t in ("unroll",):
    for n in ("more",):
        code, o, e = sh([HERE / "cypra", "build", f"{n}.cyp", "-o", OUT / f"{n}_{t}"], {"CYPRA_PTX_TRY": t})
        if code == 0:
            o = sh([OUT / f"{n}_{t}"], None, 120)[1]; found[f"without {t}, {n}"] = " ".join(x for l in o.splitlines()[1:] for x in l.split()[:2]); print(f"without '{t}':", found[f"without {t}, {n}"], flush=True)

# ---------------------------------------------------------------- the instructions of the card in the innermost loops
def loops_of(text, want=2):
    """The shortest loops in the output of cuobjdump: from the target of a jump backwards to the jump"""
    out = []
    for part in re.split(r"(?=\.text\.|Function : )", text):
        name = re.match(r"\.text\.(\S+)|Function : (\S+)", part); rows = re.findall(r"/\*([0-9a-f]{4,})\*/\s+([^;]+);", part); at = {int(a, 16): i for i, (a, _) in enumerate(rows)}
        for i, (a, t) in enumerate(rows):
            j = re.search(r"\bBRA\S*\s+(?:\S+\s*,\s*)?`?\(?(0x[0-9a-f]+)", t)
            if j and int(j[1], 16) < int(a, 16) and int(j[1], 16) in at: out.append((next((x for x in (name.groups() if name else ()) if x), "?"), [x.strip() for _, x in rows[at[int(j[1], 16)]:i + 1]]))
    return out
def instructions():
    tool = str(Path(nvcc).parent / "cuobjdump"); asm = str(Path(nvcc).parent / "ptxas"); d = OUT / "ptx"; d.mkdir(exist_ok=True); o = {}
    for n in ("loops", "more"):
        sh([HERE / "cypra", "build", f"{n}.cyp", "-o", OUT / "again"], {"CYPRA_PTX_FOLDER": str(d)})
        o[f"cuda {n}"] = [(k, v) for k, v in loops_of(sh([tool, "-sass", OUT / f"{n}_cuda"])[1]) if any(w in k for w in ("mandelbrot", "sparse"))]
    for f in sorted(d.glob("*_0.ptx")):
        if f.name.startswith(("mandelbrot", "sparse")):
            code, x, e = sh([asm, "-arch=sm_75", f, "-o", OUT / "x.cubin"]); o[f"cypra {f.stem}"] = [(f.stem, v) for _, v in loops_of(sh([tool, "-sass", OUT / "x.cubin"])[1])] if code == 0 else e[-300:]
    for k, v in o.items():
        print("\n##", k) if v else None
        for name, l in v if isinstance(v, list) else [(v, [])]:
            if len(l) < 60 and len(o) and not (k.startswith('cypra') and any('STRONG' in x for x in l)): print(f"-- {name}: {len(l)} instructions\n   " + "\n   ".join(l))
if nvcc:
    try: instructions()
    except Exception as x: print("instructions:", repr(x))

# ---------------------------------------------------------------- is everything right on this card?
if (HERE / "test_gpu.cyp").exists():
    # once as every program runs, and once with every loop on the card, also the short ones; a loop that the card cannot do is an error then
    for way, env in (("tests", None), ("tests, everything on the card", {"CYPRA_GPU": "1"})):
      for name in sorted(p.stem for p in HERE.glob("test_gpu*.cyp")):
        code, o, e = sh([HERE / "cypra", "test", name + ".cyp"], env, 400); l = (o + e).strip().splitlines(); bad = [x for x in l if not x.startswith("  ok")]
        found[f"{name}, {way}"] = t = (l[-1] if l else "") + ("" if code == 0 else " | " + " / ".join(bad)[-1200:]); print(f"{name}, {way}: {t}", flush=True)
    code, o, e = sh([sys.executable, "gpu_fuzz.py", str(int(time.time()) % 100000), "8", "--cypra", HERE / "cypra", "--keep", OUT / "fuzz"], None, 400); found["random loops"] = f"code {code}: " + (o + e).strip()[-700:]; print("random loops:", found["random loops"][-300:])
finish(0)
