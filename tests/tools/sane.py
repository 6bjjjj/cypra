#!/usr/bin/env python3
"""The tests under gcc's sanitizers (Linux): every access to memory outside of a variable, and everything that C leaves undefined, is reported by the program itself.

    python tests/tools/sane.py [-b CYPRA] [-j JOBS] [-w off|here|2] [-g BYTES] [--thread] [words]        words: only the tests whose path contains one of them

The C compiler is called through a small script that adds -fsanitize=address,undefined (or thread) to every call, for the runtime as well. The collector locks memory that no object has
(CY_LOCK in runtime/cypra.h). -g: it collects after so many bytes, which shows sooner that something was freed too early. Reports are collected by their cause: the
place in the runtime or in the C code of the program, each with the first test that shows it. -w: which versions for newer processors the programs have (compiler/src/cgen/wide.rs)."""
import collections, concurrent.futures as cf, os, pathlib, re, shutil, subprocess, sys, tempfile, time
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
CYPRA, JOBS, WIDE = os.path.abspath(take("-b", os.environ.get("CYPRA", str(ROOT / "build/bin/cypra")))), take("-j", 2), take("-w", "2"); STRESS = take("-g", ""); THREAD = "--thread" in A; WHERE = take("-t", ""); WORDS = [a for a in A if not a.startswith("-")]
T = pathlib.Path(WHERE or tempfile.mkdtemp(prefix="cypra_sane_")).resolve(); T.mkdir(exist_ok=True); CC = T / "cc"
kinds = "thread" if THREAD else "address,undefined,float-cast-overflow"
# -O1: the reports are the same as with -O3, which takes several times as long with them. Names of functions stay.
CC.write_text(f'#!/bin/bash\na=()\nfor x in "$@"; do case "$x" in -s) ;; -O3|-O2) a+=(-O1);; *) a+=("$x");; esac; done\ns={kinds}; case " $* " in *"/gc.c "*) s="{"thread" if THREAD else "undefined,float-cast-overflow -DCY_LOCKS"}";; esac  # the collector may look everywhere; it locks what is free\nexec gcc "${{a[@]}}" -g1 -fno-omit-frame-pointer -fno-optimize-sibling-calls -fsanitize=$s {"" if THREAD else "-fno-sanitize-recover=bounds"}\n'); CC.chmod(0o755)
COMMON = "detect_leaks=0:detect_stack_use_after_return=0:handle_segv=0:handle_sigbus=0:allow_user_segv_handler=1:use_sigaltstack=0:print_stacktrace=1:halt_on_error=0:second_deadlock_stack=1"
files = [p for d in ("tests/lang", "tests/regress") for p in sorted((ROOT / d).glob("*.cyp"))] + sorted((ROOT / "tests/std").glob("test_*.cyp"))
files = [p for p in files if (not WORDS or any(w in p.as_posix() for w in WORDS)) and not p.name.startswith("_") and not p.read_text(encoding="utf-8").startswith("# only on Windows")]
def one(p):
    d = T / "rep" / p.stem; shutil.rmtree(d, ignore_errors=True); d.mkdir(parents=True); env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), CYPRA_CC=str(CC), CYPRA_CACHE=str(T / "cache"), NO_COLOR="1", CYPRA_WINDOW="hidden", CYPRA_AUDIO="off")
    env.update({"CYPRA_VERSIONS": WIDE} if WIDE != "here" else {}); env.update({"CY_GC_STRESS": STRESS} if STRESS else {}); env.update({k: f"{COMMON}:log_path={d}/r" for k in ("ASAN_OPTIONS", "UBSAN_OPTIONS", "TSAN_OPTIONS")})
    pr = subprocess.Popen([CYPRA, "test" if p.parent.name == "std" else "run", p.name], cwd=p.parent, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    try: out = pr.communicate(timeout=3600)[0].decode("utf-8", "replace"); code = pr.returncode
    except subprocess.TimeoutExpired: os.killpg(pr.pid, 9); pr.communicate(); return p, None, "", []
    want = p.with_suffix(".out"); m = re.match(r"exit (\d+)", want.read_text(encoding="utf-8")) if want.exists() else None
    reps = [f.read_text(errors="replace") for f in sorted(d.iterdir())]
    if ": runtime error: " in out: reps.append(out)      # together with the address sanitizer the other one writes to stderr, whatever log_path says
    return p, code == (int(m[1]) if m else 0), out[-600:], reps
def causes(text):
    """each report: (kind, place), text"""
    for part in re.split(r"(?m)^(?==+\d+=+ERROR|==+\n?WARNING: ThreadSanitizer|\S+:\d+:\d+: runtime error|WARNING: ThreadSanitizer)", text):
        m = re.match(r"(\S+?):(\d+):\d+: runtime error: (.*)", part)
        frames = [(f, l) for f, l in re.findall(r"^\s*#\d+ \S+ in (\S+) (\S+)", part, re.M)]
        first = next((f"{f} {pathlib.Path(l.split(':')[0]).name}:{l.split(':')[1] if ':' in l else ''}" for f, l in frames if not re.match(r"(__)?(asan|ubsan|interceptor|sanitizer|tsan)|mem(cpy|move|set|cmp)$", f)), "?")
        if m: yield (re.sub(r"0x[0-9a-f]+|-?\d+(\.\d+)?(e[+-]?\d+)?", "N", m[3])[:110], first if first != "?" else f"{pathlib.Path(m[1]).name}:{m[2]}"), part
        elif "ERROR" in part[:60] or "ThreadSanitizer" in part[:80]: yield ((re.search(r"(?:AddressSanitizer|ThreadSanitizer): ([\w -]+)", part) or ["", "?"])[1].split(" on ")[0][:80], first), part
def self_test():
    """A search that finds nothing has to show that it would."""
    d = T / "tests/lang"; d.mkdir(parents=True, exist_ok=True)
    (d / "sane_self.h").write_text('#include "cypra.h"\nstatic i64 over(i64 n) { char a[8]; volatile char* p = a; for (i64 i = 0; i < n; i++) p[i] = 1; return p[0]; }\nstatic i32 sum(i32 a) { return a + 2147483647; }\nstatic i64 behind(void) { volatile u8* o = cy_alloc(16, CY_T_BYTES); return o[24]; }\n')
    (d / "sane_self.cyp").write_text('import sys\nextern "sane_self.h" def over(n: int) -> int\nextern "sane_self.h" def sum(a: i32) -> i32\nprint(sum(i32(len(sys.argv) + 5)))\nprint(over(len(sys.argv) + 8))\n')
    (d / "sane_heap.cyp").write_text('extern "sane_self.h" def behind() -> int\nprint(behind())\n')
    if THREAD: return
    got = {c[0] for f in ("sane_self", "sane_heap") for t in one(d / f"{f}.cyp")[3] for c, _ in causes(t)}
    for want in ("signed integer overflow", "stack-buffer-overflow", "use-after-poison"):
        if not any(want in g for g in got): sys.exit(f"the sanitizers do not report what they should ({want}): {got}")
if __name__ == "__main__":
    self_test()
    start = time.time(); found = collections.OrderedDict(); odd = []; print(f"{len(files)} tests, {kinds}, versions: {WIDE}, reports in {T}", flush=True)
    with cf.ThreadPoolExecutor(JOBS) as ex:
        for k, (p, right, out, reps) in enumerate(ex.map(one, files)):
            for t in reps:
                for c, part in causes(t):
                    if c not in found: found[c] = [0, p, part]; print(f"REPORT {c[0]} | {c[1]} | first in {p.relative_to(ROOT)}", flush=True)
                    found[c][0] += 1
            if not right and not reps: odd.append(p); print(f"ODD {p.relative_to(ROOT)}: {'no end' if right is None else 'another exit code'}: {out[-300:]!r}", flush=True)
            if k % 25 == 24: print(f"... {k + 1} of {len(files)}, {time.time() - start:.0f} s", flush=True)
    (T / "causes.txt").write_text("\n\n".join(f"### {n} times | {c[0]} | {c[1]} | {p}\n{part[:2500]}" for c, (n, p, part) in found.items()))
    print(f"{len(files)} tests, {len(found)} causes of reports, {len(odd)} odd ends, {time.time() - start:.0f} s"); sys.exit(bool(found or odd))
