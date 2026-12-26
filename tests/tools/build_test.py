#!/usr/bin/env python3
"""Tests of building: C headers and libraries, the cache, threads, messages. Usage: python tests/tools/build_test.py [path to cypra] [-k part of a name]"""
import os, pathlib, random, re, shutil, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
ARGS = sys.argv[1:]
PART = ARGS.pop(ARGS.index("-k") + 1) if "-k" in ARGS else ""
ARGS = [a for a in ARGS if a != "-k"]
CYPRA = os.path.abspath(ARGS[0] if ARGS else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
failures = 0


def run_to_end(cmd, limit, **more):
    """like subprocess.run, but after the time limit the program that `cypra run` has started goes as well: it would run on for ever"""
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=os.name != "nt", **{k: v for k, v in more.items() if k != "input"})
    try: out, notes = p.communicate(more.get("input"), timeout=limit); code = p.returncode
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        else: os.killpg(p.pid, 9)
        out, notes = p.communicate(); code = "no end"
    return subprocess.CompletedProcess(cmd, code, out, notes)


def run(*args, cwd, env=None, stdin=""):
    e = {k: v for k, v in os.environ.items() if k not in ("CPATH", "CYPRA_THREADS")}
    e.update({"CYPRA_STD": str(ROOT / "std"), "NO_COLOR": "1"}, **(env or {}))
    r = run_to_end([CYPRA, *map(str, args)], 300, cwd=cwd, env=e, input=stdin, stdin=subprocess.PIPE, encoding="utf-8", errors="replace")
    text = "\n".join(l for l in (r.stdout + r.stderr).splitlines() if "preparing the runtime" not in l)
    return r.returncode, text


def expect(what, got, want, code=0):
    """`want`: the whole output, or a list of parts that must occur."""
    global failures
    ok = got[0] == code and (all(w in got[1] for w in want) if isinstance(want, list) else got[1] == want)
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"\n  exit {got[0]}, expected {code}\n  got:      {got[1][:1500]!r}\n  expected: {want!r}"))
    failures += not ok


def write(folder, **files):
    for name, text in files.items():
        p = folder / name.replace("__", "/").replace("_dot_", ".")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")


def header_changes(d):
    write(d, a_dot_cyp='extern "num.h" def number() -> int\nprint(number())\n', num_dot_h='#include "deep.h"\nstatic i64 number(void) { return DEEP; }\n', deep_dot_h="#define DEEP 1\n")
    expect("header next to the program", run("run", "a.cyp", cwd=d), "1")
    write(d, deep_dot_h="#define DEEP 22\n")
    expect("a changed header of a header", run("run", "a.cyp", cwd=d), "22")
    expect("the same from another folder", run("run", d / "a.cyp", cwd=d.parent), "22")


def header_of_module(d):
    write(d, main_dot_cyp="import pkg.native\nprint(pkg.native.twice(4))\n", pkg__native_dot_cyp='extern "native.h" def c_twice(x: int) -> int\ndef twice(x: int) -> int: return c_twice(x)\n',
          pkg__native_dot_h="static i64 c_twice(i64 x) { return 2 * x; }\n")
    expect("header next to a module in a folder", run("run", "main.cyp", cwd=d), "8")


def header_named_like_ours(d):
    write(d, a_dot_cyp='import bits\nextern "list.h" def first() -> int\nextern "bits.h" def second() -> int\nprint(first(), second(), [1, 2, 3], bits.f32_bits(f32(1.0)))\n',
          list_dot_h="static i64 first(void) { return 1; }\n", bits_dot_h="static i64 second(void) { return 2; }\n")
    expect("headers of the program called list.h and bits.h", run("run", "a.cyp", cwd=d), "1 2 [1, 2, 3] 1065353216")


def header_of_library(d):
    lib = d / "lib"
    write(d, a_dot_cyp="import probe\nprint(probe.value())\n", lib__probe_dot_cyp='extern "probe.h" def cys_probe() -> int\ndef value() -> int: return cys_probe()\n',
          lib__probe_dot_h='#include "inner/part.h"\nstatic i64 cys_probe(void) { return PART; }\n', lib__inner__part_dot_h="#define PART 5\n", probe_dot_h="#error wrong file\n")
    env = {"CYPRA_STD": str(lib)}
    expect("header of a library module in CYPRA_STD", run("run", "a.cyp", cwd=d, env=env), "5")
    write(lib, inner__part_dot_h="#define PART 6\n")
    expect("a changed header of the library", run("run", "a.cyp", cwd=d, env=env), "6")
    expect("build with it", run("build", "a.cyp", "-o", "a.exe", cwd=d, env=env), "a.exe")
    expect("the built-in header without CYPRA_STD", run("run", "-", cwd=d, env={"CYPRA_STD": str(d / "none")}, stdin="import simd\nprint(simd.width() in [16, 32, 64])\n"), "True")


def calls_of_an_error(d):
    write(d, a_dot_cyp="""import json, os
def inner(xs: list[int], i: int) -> int:
    return xs[i] + 1
def middle(n: int) -> int:
    ys = [n, n + 1]
    total = 0
    for k in range(3):
        total += inner(ys, k)
    return total
def read(path: str) -> int:
    return len(os.listdir(path))
def deep(n: int) -> int:
    return deep(n - 1) + 1 if n > 0 else int("x")
def main():
    which = os.environ["WHICH"]
    assert os.environ.get("CYPRA_CALLS") is None
    if which == "own": print(middle(4))
    if which == "library": print(json.loads("{bad"))
    if which == "system": print(read("no_such_folder"))
    if which == "deep": print(deep(50))
main()
""")
    # in one piece, and in as many files as possible
    for units in ("0", "2"):
        ask = lambda which: run("run", "a.cyp", cwd=d, env={"WHICH": which, "CYPRA_UNITS": units})
        expect(f"an error in the program ({units})", ask("own"), ["a.cyp:3:12:", "IndexError: list index out of range (index 2, length 2)\ncalled from middle (a.cyp:8)\ncalled from main (a.cyp:17)"], 1)
        expect(f"an error in the library ({units})", ask("library"), ["json.cyp:", "(char 1)\ncalled from main (a.cyp:18)"], 1)
        expect(f"an error of the system ({units})", ask("system"), ["'no_such_folder'\ncalled from read (a.cyp:11)\ncalled from main (a.cyp:19)"], 1)
        expect(f"many calls ({units})", ask("deep"), ["called from deep (a.cyp:13)", "more calls\n", "called from main (a.cyp:20)"], 1)
    expect("the program alone knows no calls", run("build", "a.cyp", "-o", "a.exe", cwd=d), "a.exe")
    r = subprocess.run([str(d / "a.exe")], cwd=d, env={**os.environ, "WHICH": "own"}, capture_output=True, encoding="utf-8")
    expect("its message has a hint", (r.returncode, r.stderr.replace("\r", "")), ["IndexError: list index out of range (index 2, length 2)\nhint: run it with --debug to see the calls that led here"], 1)


def only_changed_files(d):
    """A big program is compiled in several files; a change leaves most of them as they are."""
    text = """import json, csv, re, datetime
class Item:
    name: str
    price: float
def total(xs: list[Item]) -> float: return sum([x.price for x in xs])
def names(text: str) -> list[str]: return re.compile(r"[a-z]+").findall(text)
def main():
    print(total([Item("a", 1.5), Item("b", 2.0)]), names("x y1 zz"), json.dumps({"a": [1, 2]}))
    print(next(csv.reader(["a,b"])), datetime.date(2024, 5, 17) + datetime.timedelta(days=20))
main()
"""
    out = "3.5 ['x', 'y', 'zz'] {\"a\": [1, 2]}\n['a', 'b'] 2024-06-06"
    # a program that no earlier run has left in the cache: that one might be there without its object files, and then all of them are made after the change
    m = random.randrange(10**9)
    text, out = text + f"print({m})\n", out + f"\n{m}"
    write(d, a_dot_cyp=text)
    expect("a program in files", run("run", "a.cyp", cwd=d, env={"CYPRA_UNITS": "2"}), out)
    n = random.randrange(10**9)
    # everything moves by some lines, and there is another type, another text and another function
    new = "# a comment\n\nstruct Pair:\n    a: str\n    b: int\n" + text.replace("def main():\n", f"def extra(p: Pair) -> str: return f'{{p.a}} {n} {{p.b}}'\ndef main():\n    print([extra(Pair('one', 1))])\n")
    write(d, a_dot_cyp=new)
    r = run("run", "-v", "a.cyp", cwd=d, env={"CYPRA_UNITS": "2"})
    built = sum('"-c"' in l for l in r[1].splitlines())
    expect("the same after a change", (r[0], "\n".join(l for l in r[1].splitlines() if not l.startswith('"'))), f"['one {n} 1']\n" + out)
    expect("few files are compiled again", (0, "yes" if 1 <= built <= 6 else f"{built} files"), "yes")


def full_cache(d):
    """Other programs that are built at the same time make room in the cache when it is full. A build must not lose its own files by that."""
    import time
    home = {"CYPRA_CACHE": str(d / "cache"), "CYPRA_UNITS": "2"}
    write(d, first_dot_cyp="print(1)\n", a_dot_cyp="import json, csv, re\nprint(json.dumps({'a': [1, 2]}), next(csv.reader(['a,b'])), re.findall('[a-z]+', 'x y1'))\n")
    run("run", "first.cyp", cwd=d, env=home)
    objects = d / "cache/obj"; objects.mkdir(exist_ok=True); later = time.time() + 3600
    for i in range(1990):     # newer than everything that this build makes, so its own files go first
        p = objects / f"other{i}.o"; p.write_bytes(b""); os.utime(p, (later, later))
    expect("a program in files while the cache is full", run("run", "a.cyp", cwd=d, env=home), "{\"a\": [1, 2]} ['a', 'b'] ['x', 'y']")
    expect("the full cache was cut", (0, str(len(list(objects.iterdir())) <= 1500)), "True")
    now = d / "cache/now"
    expect("the folder of the build is gone", (0, str(len(list(now.iterdir())) if now.is_dir() else 0)), "0")


def library_of_another_compiler(d):
    lib = d / "lib"
    write(d, a_dot_cyp="import probe\nprint(probe.value())\n", lib__probe_dot_cyp="extern def cys_from_the_future() -> int\ndef value() -> int: return cys_from_the_future()\n")
    what = ["error: the library in", "does not fit this compiler: the runtime of cypra", "has no 'cys_from_the_future'", "probe.cyp:1:", "unset CYPRA_STD"]
    expect("a newer library", run("run", "a.cyp", cwd=d, env={"CYPRA_STD": str(lib)}), what, 1)
    expect("a newer library, only checked", run("check", "a.cyp", cwd=d, env={"CYPRA_STD": str(lib)}), what, 1)
    write(d, b_dot_cyp="for x in range(3): print(x)\n", lib__prelude_dot_cyp="x = 1\n")
    expect("an older library", run("run", "b.cyp", cwd=d, env={"CYPRA_STD": str(lib)}), ["internal error: prelude lacks", "Does the library in", "belong to this compiler"], 101)


def thread_limit(d):
    write(d, a_dot_cyp="""import os, time
extern "thread.h" def thread_id() -> int
def work(i: int) -> int:
    time.sleep(0.004)
    return thread_id()
def main():
    limit = os.environ.get("LIMIT", "")
    if limit: os.environ["CYPRA_THREADS"] = limit
    ids = set(parallel [work(i) for i in range(100)])
    print(len(ids) if len(ids) <= 3 else "many")
main()
""", thread_dot_h="""#ifdef _WIN32
__declspec(dllimport) unsigned long __stdcall GetCurrentThreadId(void);
static i64 thread_id(void) { return (i64)GetCurrentThreadId(); }
#else
#include <pthread.h>
static i64 thread_id(void) { return (i64)pthread_self(); }
#endif
""")
    expect("one thread for loops", run("run", "a.cyp", cwd=d, env={"CYPRA_THREADS": "1"}), "1")
    expect("three threads for loops", run("run", "a.cyp", cwd=d, env={"CYPRA_THREADS": "3"}), "3" if (os.cpu_count() or 1) >= 3 else "1")
    expect("the program sets the limit itself", run("run", "a.cyp", cwd=d, env={"LIMIT": "2"}), "2" if (os.cpu_count() or 1) >= 2 else "1")
    if (os.cpu_count() or 1) >= 6:
        expect("no limit", run("run", "a.cyp", cwd=d), "many")
        expect("a limit that is no number", run("run", "a.cyp", cwd=d, env={"CYPRA_THREADS": "four"}), ["many", "CYPRA_THREADS is 'four' instead of a number from 1 on: ignored"])

# What the generator makes of loops must not silently become slow again: each of these programs has the form that is named here, in its C code.
# A form that is gone is an error even though every result is still right.
LOOPS = {
    # name: (the function, what its C code contains, what it must not contain)
    "a filter without jumps": ("def f(xs: list[int]) -> list[int]: return [x for x in xs if x % 2 == 0]", [r"\bk\w+ \+= \(bool\)"], []),
    "a filter with a computed value": ("def f(xs: list[int]) -> list[int]: return [x * 3 + 1 for x in xs if x % 2 == 0]", [r"\bk\w+ \+= \(bool\)"], []),
    "a sum in blocks": ("def f(xs: list[int]) -> int:\n    s = 0\n    for x in xs: s += x * x\n    return s", [r"\bm\d+ \|="], []),
    "a sum of floats made of integers": ("def f(xs: list[int]) -> float:\n    out = [0.0] * len(xs)\n    for i in range(len(xs)): out[i] = 1.0 / (xs[i] * 3 + 1)\n    return sum(out)", [r"bg_vf64\("], []),
    # the values of 32 rounds first, which gcc makes with vectors, then their sum in order
    "a sum of floats in order": ("def f(xs: list[int]) -> float:\n    s = 0.0\n    for i in range(len(xs)):\n        for j, x in enumerate([0.5, 1.5, 2.5] * 40): s += 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1) * x\n    return s", [r"s\d+_0\[r\d+\] = ", r"\+ s\d+_0\[30\] \+ s\d+_0\[31\];"], []),
    "two sums of floats, written out": ("def f(xs: list[int]) -> float:\n    s = t = 0.0\n    for i in range(len(xs)):\n        s = s + 1.0 / (i * i % 1024 + 1)\n        t = t - (i & 7) * 0.5\n    return s * t", [r"= v\d+ \+ s\d+_0\[0\] \+ s\d+_0\[1\]", r"= v\d+ - s\d+_1\[0\] - s\d+_1\[1\]"], []),
    "a sum of floats next to bytes": ("def f(xs: list[int]) -> float:\n    px = [u8(x & 255) for x in xs]\n    w, s = [x * 0.5 for x in xs], 0.0\n    for i in range(len(px)): s += int(px[i]) * w[i]\n    return s", [r"s\d+_0\[r\d+\] = "], []),
    "a sum of floats under a condition": ("def f(xs: list[int]) -> float:\n    s = 0.0\n    for i in range(len(xs)):\n        if i * i % 64 > 9: s += i * 0.1\n    return s", [], [r"s\d+_0\[r\d+\]"]),
    "a sum that the round looks at": ("def f(xs: list[int]) -> float:\n    s = t = 0.0\n    for x in xs:\n        s += (x - 500) * 0.1\n        if s > t: t = s\n    return s + t", [], [r"s\d+_0\[r\d+\]"]),
    # a field that no statement writes is read in front of the first write; writes name the field
    "fields of objects": ("class P:\n    def __init__(self, x: float, m: float):\n        self.x = x\n        self.v = 0.0\n        self.w = 0.0\n        self.m = m\ndef f(xs: list[int]) -> float:\n    ps = [P(x * 0.5, 1.0 + x) for x in xs[:20]]\n"
        "    for a in ps:\n        for b in ps:\n            d = a.x - b.x\n            a.v -= d * b.m\n            a.w += d * b.m\n            b.v += d * a.m\n    return sum([p.v + p.w for p in ps])", [r"const f64 f\d+_3 = v\d+->f3;", r"(v\d+->f1) = \(\1 - t\d+\);"], [r"\* v\d+->f3\b"]),
    "an element that moves inside of a list": ("def f(xs: list[int]) -> list[int]:\n    for i in range(3): xs.insert(i, xs.pop(0))\n    return xs[:5]", [r"_carry\("], [r"_pop_at\("]),
    "a part of a list that is turned around": ("def f(xs: list[int]) -> list[int]:\n    for k in range(3): xs[:k + 1] = xs[k::-1]\n    return xs[:5]", [r"_turn_part\("], [r"[^r]_set_part\("]),
    "stored elements": ("def f(xs: list[int]) -> int:\n    out = [0] * len(xs)\n    for i in range(len(xs)): out[i] = xs[i] * 5 + 1\n    return sum(out)", [r"memcpy\(old\d+_0"], []),
    "stored numbers of a fixed size": ("def f(xs: list[int]) -> int:\n    t = [i32(x) for x in xs]\n    px = [u32(0)] * (len(xs) // 4)\n    for x in range(len(px)): px[x] = u32(t[4 * x + 1]) << 8 | u32(t[4 * x])\n    return int(px[0]) + int(px[-1])", [r"memcpy\(old\d+_0", r"\be\d+ \|="], []),
    "rounded numbers": ("def f(xs: list[int]) -> int:\n    out, fs = [0] * len(xs), [x * 0.7 for x in xs]\n    for i in range(len(xs)): out[i] = int(fs[i] + 0.5)\n    return sum(out)", [r"memcpy\(old\d+_0", r"__builtin_fabs\("], []),
    "a loop without tests of indices": ("def f(xs: list[int]) -> int:\n    n = len(xs)\n    ys = [x & 7 for x in xs]\n    for i in range(1, n): ys[i] = ys[i] ^ ys[i - 1]\n    return ys[-1]", [], [r"for \(; i\w* < [^\n]*\n(?:(?!\n\}).)*cy_index"]),
    "a list of numbers of a fixed size": ("def f(xs: list[int]) -> int:\n    s = [u32(x) for x in xs]\n    t = [v | 0xFF000000 for v in s]\n    return int(t[0]) ^ int(t[-1])", [r"o\w+\[k\w+\+\+\] = "], []),
    # the blend of a picture: every place is tested in front of the row, although the loop is long
    "long arithmetic on elements": ("def blend(dst: list[u32], dw: int, src: list[u32], w: int, h: int, x: int, y: int):\n    for j in range(h):\n        for i in range(w):\n            s, k = src[j * w + i], (y + j) * dw + x + i\n"
        "            d, a = dst[k], s >> 24\n            f, g = a + 1, 256 - a\n            r = ((s >> 16 & 255) * f + (d >> 16 & 255) * g) >> 8\n            n = ((s >> 8 & 255) * f + (d >> 8 & 255) * g) >> 8\n"
        "            b = ((s & 255) * f + (d & 255) * g) >> 8\n            dst[k] = 0xFF000000 | r << 16 | n << 8 | b\n"
        "def f(xs: list[int]) -> int:\n    s, d = [u32(x * 65537) for x in xs], [u32(x * 257) for x in xs * 8]\n    n = xs[3] & 1 | 1\n    blend(d, 40 + n, s, 14 + n, n, n, n)\n    return sum([int(v) for v in d])", [r"(?s)if \(k\d+\) \{\nfor \(; h\d+ < h\d+; h\d+\+\+\) \{(?:(?!cy_index|CY_ADD|CY_MUL|\n\}).)*4278190080"], []),
    "sums of bytes": ("def add(d: list[u32], s: list[u32], at: int, n: int):\n    for i in range(n): d[at + i] = (s[i] & 255) + (d[at + i] & 255)\ndef f(xs: list[int]) -> int:\n    s = [u32(x) for x in xs]\n    t = s + s\n    add(t, s, len(s), len(s))\n    return int(t[-1])",
        [r"(?s)if \(k\d+\) \{\nfor \(; h\d+ < h\d+; h\d+\+\+\) \{(?:(?!cy_index|CY_ADD|\n\}).)*\+"], []),
    "small numbers in 32 bits": ("def g(d: list[u8], at: int, n: int) -> int:\n    s, t = 1, 0\n    for k in range(n):\n        s += int(d[at + k])\n        t += (n - k) * int(d[at + k])\n    return s ^ t\ndef f(xs: list[int]) -> int: return g([u8(x & 255) for x in xs], 1, len(xs) - 1)", [r"for \(i32 q\d+", r"i32 v\d+n = 0"], []),
    "a sum of sums": ("def f(xs: list[int]) -> int:\n    low, high = 1, 0\n    for x in [u8(x & 255) for x in xs]:\n        low += int(x)\n        high += low\n    return high", [r"for \(i32 q\d+", r"\(n\d+ - q\d+\) \*"], []),
    "conversions that are proven in front": ("def g(s: list[u8], d: list[u8], f: int, g: int):\n    for i in range(len(s)): d[i] = u8((int(s[i]) * f + int(d[i]) * g) >> 8)\ndef f(xs: list[int]) -> int:\n    a = [u8(x & 255) for x in xs]\n    b = a[:]\n    g(a, b, xs[0], 128 - xs[1] % 7)\n    return sum([int(x) for x in b])", [r"bool r\d+; \{", r"if \(r\d+\) \{"], []),
    "sums that stay at 255": ("def f(xs: list[int]) -> int:\n    a = [u8(x & 255) for x in xs]\n    b = a[:]\n    for i in range(len(a)): b[i] = u8(min(int(a[i]) + int(b[i]), 255))\n    return sum([int(x) for x in b])", [r"\(u8\)~"], []),
    "a table and a counter with steps": ("def g(d: list[u8], t: list[int]) -> int:\n    s = 0\n    for i in range(0, len(d) - 2, 3): s += t[d[i]] * 5 + int(d[i + 2])\n    return s\ndef f(xs: list[int]) -> int: return g([u8(x & 255) for x in xs], [k * k for k in range(256 + len(xs))])", [r"\bm\d+ \|=", r"<= 255LL\) break"], []),
    "a range in a variable": ("def f(xs: list[int]) -> int:\n    r = range(len(xs) * 1000)\n    s = 0\n    for i in r: s += i\n    for i in r: s ^= i\n    return s + len(r)", [], [r"(?s)// f\n(?:(?!\nstatic ).)*_(add|push|spare|reserve)\("]),
    "small helpers in a loop": ("@inline\ndef by255(x: u32) -> u32: return x +% 1 +% (x >> 8) >> 8\ndef mixed(s: u32, d: u32, f: u32) -> u32:\n    a = (s & 0xFF00FF) *% f\n    b = (d & 0xFF00FF) *% f\n    return a ^ b\n"
        "def g(d: list[u32], q: int, s: list[u32], p: int, w: int):\n    for i in range(w): d[q + i] = mixed(s[p + i], d[q + i], 77) ^ by255(s[p + i] *% d[q + i]) ^ by255(d[q + i] >> 3)\n"
        "def f(xs: list[int]) -> int:\n    s = [u32(x * 65537) for x in xs]\n    d = s + s\n    g(d, xs[0] & 7, s, xs[1] & 3, len(xs) - 9)\n    return sum([int(x) for x in d])", [r"16711935"], [r"(?s)// g\n(?:(?!\nstatic ).)*(cy_index|fn\d+\()"]),
    "squares of floats": ("def g(a: list[float], b: list[float], out: list[float]) -> float:\n    s = 0.0\n    for i in range(len(a)):\n        out[i] = (a[i] - b[i]) ** 2\n    for i in range(len(a)): s += (a[i] - b[i]) ** 2\n    return s\ndef f(xs: list[int]) -> float:\n    a = [x * 0.5 for x in xs]\n    return g(a, [x + 1.0 for x in a[::-1]], a[:])", [r"(?s)\|= -\(u64\)\(t\d+ == INFINITY\).*\|= -\(u64\)\(t\d+ == INFINITY\)"], []),
    "parts of a tuple": ("def f(xs: list[int]) -> int:\n    s = 0\n    for x in xs:\n        p = (x, x >> 4)\n        s += p[0] * p[1]\n    return s", [r"\bm\d+ \|="], []),
}
def forms_of_loops(d):
    import re
    for name, (f, has, not_) in LOOPS.items():
        write(d, a_dot_cyp=f + "\nxs = [(i * 37) % 1001 + 1 for i in range(4000)]\nprint(f(xs), f(xs[:100]), f(xs[:7] + xs[:9]))\n")
        code, text = run("build", "--emit-c", "a.cyp", cwd=d)
        lost = [x for x in has if not re.search(x, text)] + ["not " + x for x in not_ if re.search(x, text, re.S)]
        expect(f"form: {name}", (code or len(lost), " ".join(lost)), "")
        fast, slow = run("run", "a.cyp", cwd=d), run("run", "a.cyp", cwd=d, env={"CYPRA_LOOPS": "off"})
        expect(f"result: {name}", fast, slow[1])
def reasons_of_loops(d):
    write(d, a_dot_cyp="""def f(xs: list[int], at: list[int]) -> int:
    s = 0
    for i in range(len(at)):
        s += xs[at[i]] * 2
    return s
def g(xs: list[int]) -> int:
    s = 0
    for x in xs:
        if x > 9: break
        s += x * x
    return s
xs = list(range(100))
print(f(xs, xs), g(xs[1:]))
""")
    expect("why loops keep their tests", run("check", "--explain", "a.cyp", cwd=d), ["a.cyp:3: loop: one element after the other", "this index is tested in every round", "a.cyp:8: loop: ", "the loop can end early"])


def explained_classes(d):
    """`cypra check --explain` says which classes are values, and why the others are not."""
    write(d, a_dot_cyp="""from dataclasses import dataclass
@dataclass
class Vec:
    x: float
    y: float
    def __add__(self, o): return Vec(self.x + o.x, self.y + o.y)
@dataclass
class Ball:
    at: Vec
    speed: float
    def step(self): self.speed *= 0.5
class Shape:
    def area(self) -> float: return 0.0
class Square(Shape):
    def __init__(self, a: float): self.a = a
    def area(self) -> float: return self.a * self.a
@dataclass
class Wide:
    a: str
    b: str
    c: str
    d: str
class Bag:
    def __init__(self): self.items = [1, 2]
class Token:
    def __init__(self, n: int): self.n = n
wides = [Wide("a", "b", "c", "d")]
ball = Ball(Vec(1.0, 2.0) + Vec(3.0, 4.0), 1.0)
ball.step()
shapes: list[Shape] = [Shape(), Square(2.0)]
t = Token(1)
print(ball, sum(s.area() for s in shapes), len(wides), Bag().items, t is Token(1))
""")
    expect("what became of the classes", run("check", "--explain", "a.cyp", cwd=d), [
        "a.cyp:3: class Vec: its objects are values of 16 bytes, without an allocation",
        "class Ball: its objects stay in the heap: a field is assigned after __init__ (a.cyp:11)",
        "class Shape: its objects stay in the heap: the class has no fields; the class has a subclass (a.cyp:14)",
        "class Square: its objects stay in the heap: the class has a base class",
        "class Wide: its objects stay in the heap: they take 64 bytes, and the limit is 48 for objects that lists, dictionaries or other objects hold",
        "class Bag: its objects stay in the heap: a list, dictionary or set in a field",
        "class Token: its objects stay in the heap: an object is compared with `is`",
        "a.cyp: ok"])
    expect("without --explain", run("check", "a.cyp", cwd=d), "a.cyp: ok")

def versions_for_floats(d):
    """A method that works with many single floats and runs in a loop exists for newer processors, too, with short vectors."""
    write(d, r_dot_cyp="""from math import sqrt
class Ball:
    x: float
    y: float
    r: float
    def hit(self, ox: float, oy: float, dx: float, dy: float) -> float:
        a, b = ox - self.x, oy - self.y
        k = a * dx + b * dy
        c = a * a + b * b - self.r * self.r
        q = k * k - c
        if q < 0.0: return -1.0
        near, far = -k - sqrt(q), -k + sqrt(q)
        t = near if near > 0.0 else far
        return t * 0.5 + (a - b) * 0.25
def nearest(bs: list[Ball], x: float) -> float:
    best = 1e9
    for b in bs:
        t = b.hit(x, 0.5, 0.6, 0.8)
        if t > 0.0 and t < best: best = t
    return best
print(sum([nearest([Ball(i * 1.5, i * 0.5, 2.0) for i in range(9)], j * 0.1) for j in range(50)]))
""")
    code, text = run("build", "--emit-c", "r.cyp", cwd=d)
    import re
    expect("floats for newer processors", (code or not re.search(r"CY_V3 CY_16 [^;\n]*\w+_w\(", text), ""), "")
    expect("floats: the same result", run("run", "r.cyp", cwd=d), run("run", "r.cyp", cwd=d, env={"CYPRA_VERSIONS": "off"})[1])

def versions_for_processors(d):
    """Functions that exist for newer processors, too: in a program of several files, with @inline and `try`, and in the list of calls behind an error."""
    write(d, v_dot_cyp="""import sys
@inline
def scale(a: list[float], k: float):
    for i in range(len(a)): a[i] = a[i] * k + 1.0
@inline
def safe(a: list[float], text: str) -> int:
    n = 0
    try: n = int(text)
    except ValueError: n = -1
    for i in range(len(a)): a[i] = a[i] - 0.5
    return n
def add(a: list[float], b: list[float]):
    for i in range(len(a)): a[i] = a[i] + b[i]
def one(a: list[float]) -> float:
    scale(a, 2.0)
    return a[0] + safe(a, "7")
def two(a: list[float]) -> float:
    scale(a, 3.0)
    add(a, a)
    return a[-1] + safe(a, "x")
def main():
    a = [float(i) for i in range(50)]
    print(one(a), two(a), sum(a))
    if len(sys.argv) > 1:
        add(a, a[:9])
        print("not here")
main()
""")
    for env in ({}, {"CYPRA_VERSIONS": "2"}, {"CYPRA_VERSIONS": "off"}, {"CYPRA_VERSIONS": "2", "CYPRA_CPU": "basic"}):
        for units in ("0", "2"):
            e = {**env, "CYPRA_UNITS": units}; name = " ".join(f"{k}={v}" for k, v in e.items())
            expect("versions: " + name, run("run", "v.cyp", cwd=d, env=e), "8.0 592.0 14925.0")
            expect("calls of an error: " + name, run("run", "v.cyp", "x", cwd=d, env=e), ["IndexError: list index out of range (index 9, length 9)", "called from main (v.cyp:25)"], 1)


def special_instructions(d):
    """SHA and products without carries: one program gives the same with every set of instructions, in one file and in many; and it knows what it may use."""
    write(d, s_dot_cyp="""import bits, hashlib, zlib
from bits import Block
@inline
def step(x: Block, k: Block) -> Block: return bits.clmul_low(x, k) ^ bits.clmul_high(x, k)
# asks for both kinds
def both(x: Block, n: int) -> Block:
    for i in range(n):
        x = step(x, Block(0x1751997d0, u64(i)))
        x, y = bits.sha256_rounds(x, x, Block(u64(i), 5))
        x = x ^ y
    return x
class Sum:
    now: Block
    def add(self, x: Block): self.now = bits.sha256_words(self.now, x, self.now, x) ^ step(x, self.now)
def main():
    data = [u8(i * 7 & 255) for i in range(5000)]
    s = Sum(Block(1, 2))
    for b in [Block(3, 4), Block(5, 6)]: s.add(b)
    names = "md5 sha1 sha256 sha512 sha3_256 blake2b".split()
    print(both(Block(1, 2), 9), s.now, [hashlib.new(n, data).hexdigest()[:8] for n in names], zlib.crc32(data), zlib.adler32(data))
    f = lambda x: bits.clmul_low(x, x)
    print(f(Block(3, 3)), {n: hashlib.sha1(n.encode()).hexdigest()[:4] for n in names})
    print(bits.has_sha(), bits.has_clmul())
main()
""")
    code, want = run("run", "s.cyp", cwd=d, env={"CYPRA_VERSIONS": "off"}); lines = want.splitlines()
    expect("without versions", (code, lines[-1]), "False False")
    for env in ({}, *({"CYPRA_CPU": c} for c in ("basic", "basic+sha", "v2+clmul", "v3", "v3+sha+clmul")), {"CYPRA_VERSIONS": "2"}, {"CYPRA_VERSIONS": "2", "CYPRA_CPU": "basic"}, {"CYPRA_VERSIONS": "2", "CYPRA_CPU": "v3+clmul"}):
        for units in ("0", "2"):
            e = {**env, "CYPRA_UNITS": units}; name = " ".join(f"{k}={v}" for k, v in e.items()); code, got = run("run", "s.cyp", cwd=d, env=e); got = got.splitlines()
            expect("the same with " + name, (code, "\n".join(got[:-1])), "\n".join(lines[:-1]))
            cpu = env.get("CYPRA_CPU")
            if cpu: expect("nothing that was forbidden, " + name, (0, str([x for x, y in zip(got[-1].split(), ("+sha", "+clmul")) if x == "True" and y not in cpu])), "[]")


def small_functions_stay_with_their_loop(d):
    """The border between two C files must not come between a loop and a small function that only calculates, also when it has one caller:
    a call for each vector made a loop 25 times slower as soon as another function of the program had grown."""
    write(d, s_dot_cyp="""struct V:
    x: f32
    y: f32
    z: f32
    def __add__(self, o: V) -> V: return V(self.x + o.x, self.y + o.y, self.z + o.z)
    def __mul__(self, k: f32) -> V: return V(self.x * k, self.y * k, self.z * k)
def blend(a: V, b: V, t: f32) -> V: return a * t + b * (f32(1) - t)
def longer(a: V) -> V: return V(a.x if a.x > a.y else a.y, a.y * a.y + a.z * a.z, -a.z)
def mix(p: list[V], q: list[V], r: list[V]):
    for i in range(len(p)): r[i] = blend(p[i], q[i], f32(0.25))
def grow(p: list[V], r: list[V]):
    for i in range(len(p)): r[i] = longer(p[i])
def total(p: list[V]) -> float: return sum([float(v.x) + float(v.y) * 2 + float(v.z) * 3 for v in p])
def main():
    p = [V(f32(i), f32(i * 2), f32(3)) for i in range(100)]
    q = [V(f32(1), f32(i), f32(4)) for i in range(100)]
    r = p.copy()
    mix(p, q, r)
    print(total(r))
    grow(r, r)
    print(round(total(r), 1))
main()
""")
    want = None
    for units in ("0", "2"):
        got = run("run", "s.cyp", cwd=d, env={"CYPRA_UNITS": units}); want = want or got[1]
        expect(f"small functions, CYPRA_UNITS={units}", got, want)
    cache = d / "cache"; run("build", "s.cyp", "-o", "s.exe", "-v", cwd=d, env={"CYPRA_UNITS": "2", "CYPRA_CACHE": str(cache)})
    lines = [l for f in cache.rglob("*.c") for l in f.read_text(encoding="utf-8", errors="replace").splitlines()]
    for name in ("blend", "longer", "V.__add__", "V.__mul__"):
        found = [l for l in lines if l.startswith("static") or l.startswith("inline") or " fn" in l[:60]]; found = [l for l in found if l.endswith(f"{{ // {name}")]
        expect(f"{name} stands in each file that calls it", (0, "always" if found and all("always_inline" in l for l in found) else f"{found or 'no definition'}"[:400]), "always")


def loops_in_lanes(d):
    """Loops whose rounds need a different number of steps run side by side (cgen/masks.rs), with the results of one after the other."""
    write(d, m_dot_cyp="""class Env:
    def __init__(self): self.limit = 60
def steps(cr: float, ci: float, env: Env) -> int:
    zr, zi = 0.0, 0.0
    for i in range(env.limit):
        if zr * zr + zi * zi > 4.0: return i
        zr, zi = zr * zr - zi * zi + cr, 2.0 * zr * zi + ci
    return env.limit
def picture(w: int, h: int) -> int:
    n, env = 0, Env()
    for y in range(h):
        for x in range(w): n = (n * 7 + steps(3.0 * x / w - 2.2, 2.4 * y / h - 1.2, env)) % 1000003
    return n
def longest(top: int) -> int:
    best = 0
    for i in range(1, top):
        n, c = i, 0
        while n != 1: n, c = n // 2 if n % 2 == 0 else 3 * n + 1, c + 1
        best = max(best, c)
    return best
def roots(xs: list[float], out: list[float]):
    for i in range(len(xs)):
        x = xs[i]
        while abs(x * x - xs[i]) > 1e-9: x = 0.5 * (x + xs[i] / x)
        out.append(x)
def carried(n: int) -> int:
    k = 0
    for i in range(n):
        while k < i * 3: k += 2
    return k
out: list[float] = []
roots([0.5 * i for i in range(1, 60)], out)
print(picture(90, 40), longest(3000), sum(out), carried(100))
""")
    want = run("run", "m.cyp", cwd=d, env={"CYPRA_MASKS": "off"})[1]
    for env in ({}, {"CYPRA_MASKS": "always"}, {"CYPRA_MASKS": "always", "CYPRA_CPU": "basic"}, {"CYPRA_MASKS": "always", "CYPRA_VERSIONS": "2"}):
        expect("rounds side by side: " + " ".join(f"{k}={v}" for k, v in env.items()), run("run", "m.cyp", cwd=d, env=env), want or "a result")
    code = run("build", "m.cyp", "--emit-c", cwd=d)[1]
    expect("loops in lanes", (0, f"{code.count('static BgPace') >= 3} {'BG_MASK_ANY(' in code}"), "True True")
    expect("no loops in lanes", (0, str("BgPace" in run("build", "m.cyp", "--emit-c", cwd=d, env={"CYPRA_MASKS": "off"})[1])), "False")
    expect("what became of the loops with lanes", (0, str(run("check", "--explain", "m.cyp", cwd=d)[1].count("run side by side"))), "3")


def lanes_elsewhere(d):
    """What loops in lanes are made of (runtime/gen.h), as other processors than x86 compute it: nobody here has one to run the tests on."""
    text = (ROOT / "runtime/gen.h").read_text(encoding="utf-8")
    write(d, lanes_part_dot_h=text[text.index("/* Rounds of a loop side by side in lanes"):text.index("/* x % n and x // n in a loop that leaves n alone")])
    exe = d / ("lanes.exe" if os.name == "nt" else "lanes")
    c = subprocess.run(["gcc", "-O2", "-w", "-I", str(d), str(ROOT / "tests/tools/lanes_test.c"), "-o", str(exe), "-lm"], capture_output=True, text=True)
    r = subprocess.run([str(exe)], capture_output=True, text=True) if c.returncode == 0 else c
    expect("lanes on other processors", (r.returncode, r.stdout + r.stderr), ["0 wrong; ways: 0 plain"])


def explained_loops(d):
    """`cypra check --explain` says which loops can use vectors, and what is in the way in the others."""
    write(d, a_dot_cyp="""import math
def add(a: list[float], b: list[float]):
    for i in range(len(a)):
        a[i] = a[i] + b[i]
def clean(a: list[str]) -> int:
    n = 0
    for x in a: n = max(n, len(x.strip()))
    return n
def product(a: list[int]) -> int:
    p = 1
    for x in a: p *= x
    return p
def down(a: list[float]) -> int:
    n = 0
    for x in a: n += math.floor(x)
    return n
def look(a: list[int], at: int) -> int:
    n = 0
    while a[at] != 0: at, n = a[at], n + 1
    return n
x = [1.0, 2.0, 3.5]
add(x, x)
print(clean(["a "]), product([3, 4]), down(x), look([1, 2, 0], 0))
""")
    if (os.uname().machine if hasattr(os, "uname") else os.environ.get("PROCESSOR_ARCHITECTURE")) in ("x86_64", "AMD64"):
        expect("what became of the loops", run("check", "--explain", "a.cyp", cwd=d), [
            "a.cyp:3: loop: no test is left inside. Several elements are computed at once",
            "a.cyp:7: loop: one element after the other, because every round calls",
            "a.cyp:11: loop: one element after the other, because every round tests whether a number got too large",
            "a.cyp:15: loop: no test is left inside",
            "a.cyp:19: loop: one element after the other, because every round tests",
            "a.cyp: ok"])


def arrays_in_one_loop(d):
    """An expression of arrays is one loop that makes one array (check/fuse.rs), --explain says so, and why another one is not; without it the results are the same."""
    write(d, f_dot_cyp="""import numpy as np
def noisy(v):
    v[0] = 5.0
    return 2.0
def main():
    x = np.arange(4000) / 7.0
    y = x - 3.0
    r = 3.0 * x * x + y / (x + 1.0) - 2
    s = np.sqrt(x * x + y * y) * 0.5
    t = x * y + noisy(x)
    u = x + y
    v = np.arange(5, dtype=np.int32) * 2 + 1
    print(float(r.sum()), float(s.sum()), float(t.sum()), float(u.sum()), v)
main()
""")
    code, text = run("check", "--explain", "f.cyp", cwd=d)
    expect("expressions that became one loop", (code, text), [
        "f.cyp:8: 6 operations on arrays became one loop, which makes one new array", "f.cyp:9: 5 operations on arrays became one loop, which makes one new array",
        "f.cyp:10: 2 operations on arrays make 2 new arrays: the operand at line 10, column 17 may have effects or raise after an operation is done",
        "f.cyp:12: 2 operations on arrays make 2 new arrays: an array has elements of another type than float, f32 and int"])
    expect("a single operation is no news", (0, str(text.count("f.cyp:11"))), "0")
    on, off = run("run", "f.cyp", cwd=d), run("run", "f.cyp", cwd=d, env={"CYPRA_FUSE": "off"})
    expect("the same results without it", on, off[1])
    c = [run("build", "f.cyp", "--emit-c", cwd=d, env=e)[1].count("_fuse_row_") for e in ({}, {"CYPRA_FUSE": "off"})]
    expect("one function for each form in the C code", (0, str((c[0] >= 2, c[1]))), "(True, 0)")
    if sys.platform == "linux":
        # large lists of numbers cost the collector nothing, so that their garbage does not have to wait (next_budget in gc.c)
        write(d, m_dot_cyp="import numpy as np\ndef main():\n    x = np.ones((1000, 128))\n    y = np.ones((128, 128)) / 200.0\n    for k in range(200): x = np.tanh(x @ y) + 0.25\n    top = [l for l in open('/proc/self/status').read().split('\\n') if l.startswith('VmHWM')][0]\n    print('little' if int(top.split()[1]) < 24000 else top)\nmain()\n")
        expect("200 rounds with arrays of 1 MB need little memory", run("run", "m.cyp", cwd=d), "little")


def blocks_take_vectors(d):
    """The C text of a block may be right and gcc still makes no vectors of it: a hint about the size of a result was enough for that. So gcc is asked."""
    if (os.uname().machine if hasattr(os, "uname") else os.environ.get("PROCESSOR_ARCHITECTURE")) not in ("x86_64", "AMD64"): return
    line = "def f(xs: list[int], r: int) -> list[int]: return [{}]\nprint(f([int(x) for x in input().split()], 5))\n"
    for what, text, mark in (("a rest by a constant", "(x * 3 + r) % 1000 for x in xs", "bg_mod31("), ("a quotient by a constant", "(x - r) // 10 for x in xs", "bg_div31("), ("a filter", "x for x in xs if x % 2 == 0", "p{}[q"),
                             ("a filter with a product", "x * 3 for x in xs if x > r", "p{}[q")):
        write(d, v_dot_cyp=line.format(text)); c = run("build", "v.cyp", "--emit-c", cwd=d)[1]; (d / "v.c").write_text(c, encoding="utf-8"); rows = c.split("\n")
        r = subprocess.run(["gcc", "-std=gnu17", "-w", "-O3", "-fno-math-errno", "-ffp-contract=off", "-fopt-info-vec-optimized", "-I", str(ROOT / "runtime"), "-c", "v.c", "-o", "v.o"], cwd=d, capture_output=True, text=True)
        loops = [int(l.split(":")[1]) for l in r.stderr.split("\n") if l.startswith("@program:") and "loop vectorized using 32 byte vectors" in l]
        places = [i + 1 for i, l in enumerate(rows) if (re.search(mark.replace("[", r"\[").format(r"\d+_\d+"), l) if "{" in mark else mark in l)]
        expect(f"{what} takes vectors", (r.returncode, str(any(0 <= p - l <= 8 for p in places for l in loops))), "True")


def optimisations_are_there(d):
    """Programs stay right when an optimisation silently stops working, only slower. So the C code has to show it."""
    import re
    def shows(what, text, *patterns, never=()):
        write(d, o_dot_cyp=text)
        code, c = run("build", "o.cyp", "--emit-c", cwd=d)
        missing = [p for p in patterns if not re.search(p, c)] + [f"not {p}" for p in never if re.search(p, c)]
        expect(what, (code, "missing: " + ", ".join(missing) if missing else "yes"), "yes")
    shows("a filter without jumps", "def main():\n    xs = [i * 7919 % 1003 for i in range(100000)]\n    ys = [x for x in xs if x % 2 == 0]\n    print(len(ys))\nmain()\n", r"k\d+_\d+ \+= \(bool\)")
    shows("a rest by a constant is a short product", "def f(xs, r): return [(x * 3 + r) % 1000 for x in xs]\nprint(f([int(x) for x in input().split()], 5))\n", r"bg_mod31\(")
    shows("a filter packs numbers with AVX2", "def f(n):\n    keep = [i % 3 == 0 for i in range(n)]\n    return [i for i in range(n) if keep[i]]\ndef main():\n    out = []\n    for i in range(10): out.append(f(int(input()))[-1])\n    print(out)\nmain()\n", r"= bg_pack\(")
    shows("a slice goes straight to its place", "def main():\n    p = [int(x) for x in input().split()]\n    k = p[0]\n    p[:k + 1] = p[k::-1]\n    print(p)\nmain()\n", r"_turn_part\(", never=[r"= L\d+_slice\("])
    shows("a slice of another list, too", "def main():\n    p = [int(x) for x in input().split()]\n    q = p + p\n    k = p[0]\n    q[1:k] = p[2:k + 1]\n    print(q)\nmain()\n", r"_set_part\(", never=[r"= L\d+_slice\("])
    shows("the power of one half is a root", "def f(xs, ys):\n    s = 0.0\n    for i in range(len(xs)):\n        d2 = xs[i] * xs[i] + ys[i] ** 2\n        s += 1.0 / (d2 * d2 ** 0.5)\n    return s\nprint(f([float(input())], [2.0]))\n", r"\bsqrt\(\w+\)", never=[r"bg_fpow\(\w", r"[^_]pow\("])
    shows("keys of several parts are sorted as numbers", "rows = [(str(i), i) for i in range(9)]\nrows.sort(key=lambda r: (r[0], -r[1]))\nprint(rows)\n", r"#define K_WORDS 3")
    shows("a loop that only skips characters looks at many at once", "def end(s: str, i: int) -> int:\n    while i < len(s) and (s[i].isalnum() or s[i] == '_'): i += 1\n    return i\nprint(end(input(), 0))\n", r"BG_VFIRST\(|= bg_run\(v")
    shows("also when it does something else for few of them", "def end(s: str, i: int) -> int:\n    n = 0\n    while i < len(s):\n        c = s[i]\n        if c == '\"': break\n        if c == '#':\n            n += 1\n            i += 2\n        else: i += 1\n    return i + n\nprint(end(input(), 0))\n", r"= bg_run\(v")
    shows("so does one that does something for few characters only", "def marks(s: str) -> int:\n    n = 0\n    for i, c in enumerate(s):\n        if c == '\"' or c < ' ': n += i\n    return n\nprint(marks(input()))\n", r"= bg_run\(")
    shows("a set of words that never changes is a table", "WORDS = {'if', 'else', 'while', 'for', 'return'}\nprint([w in WORDS for w in input().split(',')])\n", r"bg_in_table\(", never=[r"_has\("])
    shows("also in a function", "WORDS = {'if', 'else', 'while', 'for', 'return'}\ndef known(s: str) -> list[bool]: return [w in WORDS for w in s.split(',')]\ndef main(): print(known(input()), known('if'))\nmain()\n", r"bg_in_table\(", never=[r"_has\("])
    shows("a set of words that changes is none", "WORDS = {'if', 'else', 'while', 'for', 'return'}\nWORDS.add(input())\nprint([w in WORDS for w in input().split(',')])\n", r"_has\(", never=[r"bg_in_table\("])
    shows("a loop over words makes no list of them", "def main():\n    n = 0\n    for w in input().split(): n += len(w)\n    print(n)\nmain()\n", r"cy_split_start\(", never=[r"cy_str_split\("])
    shows("a list that is filled and joined is the text", "def main():\n    out = []\n    for i in range(9): out.append(f'{i};')\n    print(''.join(out))\nmain()\n", r"CySB pb\d+;", r"cy_sb_text\(", never=["CyListStr_"])
    shows("also in functions that get it", "def put(n: int, out: list[str]):\n    if n > 0: put(n - 1, out)\n    out.append(str(n))\ndef main():\n    out = []\n    put(9, out)\n    print(', '.join(out))\nmain()\n", r"cy_pieces_put\(|cy_pieces_add\(", r"cy_pieces_text\(", never=[r"cy_str_join\("])
    shows("also when somebody asks whether there is something in it", "def main():\n    word, all = [], []\n    for c in input() + ' ':\n        if c != ' ': word.append(c)\n        elif word:\n            all.append(''.join(word))\n            word = []\n    print(all)\nmain()\n", r"CySB pb\d+;", r"pn\d+ != 0", never=[r"cy_str_join\("])
    shows("also when the list comes from a function", "def make(n: int) -> list[str]:\n    out = []\n    fill(out, n)\n    return out\ndef fill(out: list[str], n: int):\n    for i in range(n): out.append(str(i))\ndef main(): print(''.join(make(int(input()))), ''.join(make(3)))\nmain()\n", r"cy_pieces_text\(|cy_sb_text\(", never=[r"cy_str_join\("])
    shows("a list that something else looks at stays one", "def main():\n    out = []\n    for i in range(9): out.append(str(i))\n    print(out[-1], ''.join(out))\nmain()\n", r"cy_str_join\(", never=[r"cy_sb_text\(", r"cy_pieces_"])
    shows("an assert is one jump to a cold function", "def f(a: list[int]) -> int:\n    n = 0\n    for x in a:\n        assert x > 0\n        n += x\n    return n\nprint(f([1, 2]))\n", r"if \(CY_UNLIKELY\(.*raise\d+\(")
    shows("a small class is a value", "class V:\n    def __init__(self, x: float, y: float):\n        self.x = x\n        self.y = y\n    def __add__(self, o): return V(self.x + o.x, self.y + o.y)\ndef main():\n    v = V(0.0, 1.0)\n    for i in range(9): v = v + V(float(i), 1.0)\n    print(v.x, v.y)\nmain()\n",
          r"C(\d+) v\d+ = \{0\};(.|\n)*v\d+ = \(\{ C\1 t\d+ = \{0\};|C(\d+) v\d+ = \{0\};(.|\n)*v\d+ = fn\d+\(")
    shows("a table of objects is static data", "from dataclasses import dataclass\n@dataclass\nclass P:\n    x: int\n    name: str\nT = [P(1, 'one'), P(2, 'two'), P(3, 'three')]\ndef main():\n    n = 0\n    for p in T: n += p.x\n    print(n)\nmain()\n", r"static C\d+ const KT")
    if os.uname().machine == "x86_64" if hasattr(os, "uname") else os.environ.get("PROCESSOR_ARCHITECTURE") == "AMD64":
        wide = lambda what, text, *names, never=(): shows(what, text, *[rf"CY_V3 [^;\n]*\w+_w\([^;\n]*// {n}\n" for n in names], never=[rf"CY_V3 [^;\n]*// {n}\n" for n in never])
        loops = "def add(a: list[float], b: list[float], out: list[float]):\n    for i in range(len(a)): out[i] = a[i] * 2.0 + b[i]\n"
        wide("a loop over numbers exists for newer processors, too", loops + "def main():\n    a = [float(i) for i in range(int(input()))]\n    add(a, a, a)\n    print(a)\nmain()\n", "add")
        wide("so do sized numbers", "def on(a: list[u32], b: list[u32], out: list[u32]):\n    for i in range(len(a)): out[i] = (a[i] & 0xFF00FF) | (b[i] >> 8 & 0xFF)\na = [u32(i) for i in range(int(input()))]\non(a, a, a)\nprint(a)\n", "on")
        wide("and loops that count bits", "def count(a: list[u64]) -> int:\n    n = 0\n    for x in a: n += x.bit_count()\n    return n\nprint(count([u64(i) for i in range(int(input()))]))\n", "count")
        wide("and loops that round", "import math\ndef low(a: list[float]) -> int:\n    n = 0\n    for x in a: n += math.floor(x)\n    return n\nprint(low([i / 3 for i in range(int(input()))]))\n", "low")
        shows("each part of a parallel loop has its checks in front, and vectors", "def f(a: list[float], b: list[float], out: list[float], k: int):\n    parallel for i in range(len(out)): out[i] = a[i] * 2.0 + b[i + k]\ndef main():\n    n = int(input())\n    a = [i * 0.5 for i in range(n + 3)]\n    out = [0.0] * n\n    f(a, a, out, 3)\n    print(sum(out))\nmain()\n",
              r"CY_V3 void par\d+_w\(")
        wide("and loops with many `a & ~b`", "@inline\ndef mix(a: u64, b: u64, c: u64) -> u64: return a ^ ~b & c\ndef turn(a: u64, n: int) -> u64:\n    b, c = a, a\n    for i in range(n):\n        a, b, c = mix(a, b, c), mix(b, c, a), mix(c, a, b)\n        a, b, c = mix(b, a, c), mix(c, b, a), mix(a, c, b)\n        a, b, c = mix(a, b, c), mix(b, c, a), mix(c, a, b) +% 1\n    return a ^ b ^ c\nprint(turn(5, int(input())))\n", "turn")
        shows("functions with SHA and products without carries have a version for them", "import hashlib, zlib\nd = input().encode()\nprint(hashlib.sha256(d).hexdigest(), hashlib.sha1(d).hexdigest(), zlib.crc32(d))\n",
              *[rf'target\("{isa},sse4\.1,ssse3"\)\)\) [^;\n]*\w+_x\([^;\n]*// {f}\n' for isa, f in (("sha", "_sha256_steps"), ("sha", "_sha1_steps"), ("pclmul", "_crc32"))], r"return \(cy_special & 1\) == 1 \? (\w+)_x\([^;]*: (cy_cpu >= 3 \? \1_w\([^;]*: )?\1_b\(")
        wide("a loop over texts has one version", "def total(a: list[str]) -> int:\n    n = 0\n    for x in a: n += len(x.strip())\n    return n\nprint(total(input().split()))\n", never=["total"])
    write(d, o_dot_cyp="print(1)\n")
    if (os.uname().machine if hasattr(os, "uname") else os.environ.get("PROCESSOR_ARCHITECTURE")) in ("x86_64", "AMD64"):
        code, c = run("build", "o.cyp", "-o", "o.exe", "--native", "-v", cwd=d)
        expect("--native takes the instructions of this processor, not gcc's guess of its name", (code, " ".join(o for o in ("-march=native", "-mtune=generic") if o in c)), "-march=native -mtune=generic")
    shows("the parent lies in memory before its children", "class T:\n    def __init__(self, n: int, l: T? = None, r: T? = None):\n        self.n = n\n        self.l = l\n        self.r = r\ndef make(d: int) -> T: return T(d) if d == 0 else T(d, make(d - 1), make(d - 1))\nprint(make(3).n)\n", r"C\d+\* const t\d+ = ")

    find = r"BG_VFIRST\(BG_SCAN_BYTES"
    shows("a while loop looks for a byte with vectors", "def f(s: str, i: int) -> int:\n    while i < len(s) and s[i] not in \" ,;\": i += 1\n    return i\nd = input().encode()\ni = 0\nwhile d[i] >= 32 and d[i] != 34: i += 1\nprint(f(input(), 0), i)\n", find + r"(.|\n)*" + find)
    shows("a for loop, any() and an enumeration do", "def main():\n    d = input().encode()\n    s = input()\n    for i in range(len(d)):\n        if d[i] == 44: break\n    print(any(c == 34 for c in d))\n    for k, c in enumerate(s):\n        if c == \"x\" or c.isdigit():\n            print(k)\n            break\nmain()\n", find + r"(.|\n)*" + find + r"(.|\n)*" + find)
    shows("@inline is a promise, but not for loops", "@inline\ndef mix(a: u64, b: u64) -> u64:\n    c = a ^ b\n    if c == u64(5): return a\n    c ^= c >> 7\n    d = c *% 31\n    c = d ^ c << 3\n    return c +% d\n@inline\ndef total(xs: list[u64]) -> u64:\n    s = u64(0)\n    for x in xs: s = mix(s, x)\n    return s\nn = u64(int(input()))\nprint(total([n, 2]), mix(n, 3))\n",
          r"static inline __attribute__\(\(always_inline\)\) [^;\n]*// mix\n", never=[r"always_inline\)\) [^;\n]*// total\n"])
    shows("the bytes of a text are not copied", "def f(s: str) -> int:\n    b = s.encode()\n    n = 0\n    for i in range(0, len(b), 3): n += int(b[i])\n    return n + len(s.encode())\nprint(f(input()))\n", r"->data = \(u8\*\)CY_S_DATA\(text_v", never=[r"cy_str_encode"])
    shows("numbers out of bytes need no text", "d = input().encode()\nprint(int(d[1:4]), float(d[2:9]))\n", r"bg_bytes_int\(", r"cy_parse_float\(cy_number_view\(", never=[r"cy_bytes_decode\(", r"cy_decode\("])
    shows("a float from digits and exponent needs no text", "m = int(input())\nprint(float(f\"{m}e{m % 7}\"))\n", r"= cy_scaled\(|cy_scaled\(m_ < 0")
    shows("the usual formats are read by the compiler", "x = float(input())\nn = int(x)\nprint(f\"{x:.2f} {n:04x} {n:5}\")\n", r"cy_sb_fixed\(", r"cy_sb_pad\((.|\n)*cy_sb_pad\(", never=[r"cy_fmt_"])
    shows("numbers are written straight into a list of bytes", "out: list[u8] = []\nfor k in range(int(input())): out += f\"{k},{k:04x};\".encode()\nprint(out.decode())\n", r"\.cap = \(i64\)1 << 40;(.|\n)*cy_sb_pad\(", never=[r"cy_sb_encode"])

    # cgen/pairs.rs: no hidden tuple is left, and the tests of both indices go in front of the loop
    pair = "def f(d: list[int], w: int, s: list[int], n: int, x: int, y: int):\n    for j in range(n):\n        for i in range(n):\n            a, k = s[j * n + i], (y + j) * w + x + i\n            d[k] = a & 255\ndef main():\n    d, n = [0] * 900, int(input())\n    f(d, 30, [7] * (n * n), n, 1, 2)\n    print(sum(d))\nmain()\n"
    shows("several names in one line are single variables", pair, r"d\d+\[v\d+\] = \(\(i64\)\(v\d+ & 255LL\)\)|d\d+\[v\d+\] = ", never=[r"v\d+ = v\d+\.f1"])
    shows("a pair from a small function", "def halves(n: int): return n // 2, n - n // 2\ndef main():\n    t = 0\n    for i in range(100):\n        a, b = halves(i)\n        t += a * 3 + b\n    print(t)\nmain()\n", r"v\d+ = ", never=[r"\.f1", r"fn\d+\(void\) \{ // halves", r"// halves"])
    # exprs.rs, changes.rs: the method cannot make the list longer
    shows("a method of an element takes it where it is", "struct V:\n    x: float\n    y: float\n    def __add__(self, o: V) -> V: return V(self.x + o.x, self.y + o.y)\ndef f(a: list[V], b: list[V], c: list[V]):\n    for i in range(len(c)): c[i] = a[i] + b[i]\ndef main():\n    a = [V(float(i), 1.0) for i in range(int(input()))]\n    c = a[:]\n    f(a, a[:], c)\n    print(c[3].x)\nmain()\n",
          r"= fn\d+\(&", never=[r"void\* d(t?)\d+ = l\1\d+->data"])
    shows("small functions with structs are inline", "struct V:\n    x: float\n    y: float\n    def __add__(self, o: V) -> V: return V(self.x + o.x, self.y + o.y)\ndef main():\n    v = V(1.0, 2.0)\n    for i in range(int(input())): v = v + v\n    print(v.x)\nmain()\n", r"static inline C\d+ fn\d+\(")
    # nest.rs: behind a condition, and in a field
    shows("the address of a list is read once", "class W:\n    def __init__(self, n: int): self.look, self.n = [i * 3 for i in range(n)], n\ndef f(w: W, xs: list[int]) -> int:\n    t = 0\n    for x in xs:\n        while x > 0:\n            if x & 1: t += w.look[x & 7]\n            x >>= 1\n    return t\nprint(f(W(int(input())), [5, 6, 700]))\n", r"d\d+ = r\d+->data", never=[r"t\d+->data\[cy_index"])
    # divides.rs: the count of divisors runs with vectors when the numbers are small, and the trial division needs no remainder
    shows("does i divide n", "def count(n: int) -> int:\n    c = 0\n    for i in range(2, n):\n        if n % i == 0: c += 1\n    return c\ndef first(n: int) -> int:\n    i = 2\n    while i * i <= n:\n        if n % i == 0: return i\n        i += 1\n    return n\nk = int(input())\nprint(count(k), first(k))\n",
          r"BG_NEAR\(v\d+\)", r"bg_divides\(v\d+, v\d+\)", r"bg_divides_(any|or)\(")
    shows("a list that is only indexed is not made", "def main():\n    n, t = int(input()), 0\n    for i in range(n): t += [1, 3, 5, 7][i & 3] + [i, n, t][i % 3] + (2, 4, 6, 8)[i & 3]\n    print(t)\nmain()\n", r"KT\w+\[(.|\n)*KT\w+\[", never=[r"L\d+_new\("])


def python_callbacks(d):
    """Functions that only Python refers to stay alive: every form of function, one and many (the table of the bridge grows), with much garbage between."""
    forms = {"a lambda": "lambda x: int(x) + k", "a nested function": "nested(k)", "a method": "Adder(k).add", "a function with a list": "with_list([k, k + 1])", "a function with a text": "with_text('a text of more than fifteen bytes ' + str(k), k)",
             "a function that holds another": "outer(lambda x: int(x) + k)"}
    for many in (1, 300):
        for name, form in forms.items():
            write(d, a_dot_cyp=f"""from python import builtins
class Adder:
    def __init__(self, n: int):
        self.parts = [n, 0, 0]
    def add(self, x) -> int: return int(x) + sum(self.parts)
def nested(n: int):
    def f(x) -> int: return int(x) + n
    return f
def with_list(xs: list[int]): return lambda x: int(x) + xs[0]
def with_text(s: str, n: int): return lambda x: int(x) + n + len(s) - len(s)
def outer(f): return lambda x: f(x)
def one(table, k: int): table.append({form})      # a call for each: functions made in a loop share the variable of the loop, in Python, too
def register():
    table = builtins.list()
    for k in range({many}): one(table, k)
    return table
def main():
    table = register()
    wrong = 0
    for round_ in range(3):
        filler = [[i, i + 1] for i in range(3000)]
        for k in range({many}): wrong += int(int(table[k](1000)) != 1000 + k)
    print("wrong:", wrong, len(filler))
main()
""")
            got = run("run", "a.cyp", cwd=d, env={"CY_GC_STRESS": "4096"})
            if "Python" in got[1] and "not found" in got[1]:
                print("no Python library here: not tested")
                return
            expect(f"Python calls {name}, {many} of them", got, "wrong: 0 3000")


def fetched_ahead(d):
    """Loops for which the compiler can tell what later rounds need from memory, and others that must stay as they are (compiler/src/cgen/ahead.rs)."""
    head = """import heapq, sys
from collections import OrderedDict, deque
class P:
    v: int
    q: P?
    def get(self) -> int: return self.v
def find(up: list[int], x: int) -> int:
    while up[x] != x: x = up[x]
    return x
class V:
    def __init__(self, a: int, b: int):
        self.a = a
        self.b = b
class Random:
    def __init__(self, seed: int): self.state = seed
    def next(self) -> int:
        self.state = self.state * 48271 % 2147483647
        return self.state
seed = 5
def draw() -> int:
    global seed
    seed = seed * 48271 % 2147483647
    return seed
def f(vs: list[V], xs: list[int], ys: list[int], rows: list[list[int]], ps: list[P], d: dict[int, P], names: dict[str, int], s: set[int], words: list[str]) -> int:
    t, r = 0, 5
"""
    tail = """
    return t
def main():
    n = len(sys.argv) * 1000
    a = list(range(n))
    ps = [P(i, None) for i in a]
    print(f([V(i, i) for i in a], a, a[:], [[i] for i in a], ps, {i: ps[i] for i in a}, {str(i): i for i in a}, set(a), [str(i) for i in a]))
main()
"""
    loops = [("elements in the order of another list", "for y in ys: t += xs[y]", 1), ("the same with a counter", "for k in range(len(ys)): t += xs[ys[k]]", 1),
             ("a comprehension", "t = sum(xs[y] for y in ys if xs[y] > 3)", 1), ("two lists", "for k, (x, y) in enumerate(zip(xs, ys)): t += xs[y] * ys[x] + k", 2),
             ("neighbours", "for x in xs:\n        for y in rows[x]: t += ys[y]", 4), ("keys", "for x in xs: t += int(x in s)", 3), ("texts as keys", "for w in words: names[w] = names.get(w, 0) + 1", 5),
             ("pieces of a text as keys", "text = ''.join(words)\n    for k in range(len(text) - 4): names[text[k:k + 4]] = k", 3), ("objects behind keys", "for x in xs: t += d[x].v", 4), ("objects", "for p in ps: t += p.v", 1), ("objects behind objects", "for p in ps:\n        if p.q is not None: t += p.q.v", 2),
             ("a method", "for p in ps: t += p.get()", 1), ("a search", "for x, y in zip(xs, ys): t += int(find(xs, x) == find(xs, y))", 2),
             ("a queue", "q = deque([0])\n    while q: q.append(xs[q.popleft()])", 1), ("a heap", "h = [0]\n    while h: heapq.heappush(h, xs[heapq.heappop(h)])", 1),
             ("random numbers", "for _ in range(len(xs)):\n        r = r * 48271 % 2147483647\n        t += xs[r % len(xs)]", 1), ("those of an object", "g = Random(5)\n    for _ in range(len(xs)): t += xs[g.next() % len(xs)] + ys[g.next() % len(ys)]", 2),
             ("those of a function with a global variable", "for _ in range(len(xs)): t += xs[draw() % len(xs)]", 1), ("objects that are values", "for y in ys: t += vs[y].a + vs[y].b", 1),
             ("a part of a list", "for y in ys[3:]: t += xs[y]", 1), ("backwards", "for y in reversed(ys): t += xs[y]", 1), ("a cache", "c: OrderedDict[int, int] = OrderedDict()\n    for y in ys:\n        n = c.get(y)\n        c[y] = 1 if n is None else n + 1\n        c.move_to_end(y)", 2),
             ("a parallel loop", "parallel for x in xs: t += ys[x]", 1),
             ("one element after the other", "for k in range(len(xs)): t += xs[k] + ys[k // 2]", 0), ("a few rounds", "for k in range(10): t += xs[ys[k]]", 0), ("one place", "for y in ys: t += xs[3]", 0)]
    for name, loop, least in loops:
        write(d, a_dot_cyp=head + "    " + loop + tail)
        code, text = run("run", "--emit-c", "a.cyp", cwd=d)
        n = text.count("__builtin_prefetch") if "parallel" in loop else text.partition("{ // f\n")[2].partition("\n}\nstatic ")[0].count("__builtin_prefetch")
        expect("memory ahead of time: " + name, (code, str(n >= least if least else n == 0)), "True")
        if n:
            code, text = run("run", "--emit-c", "a.cyp", cwd=d, env={"CYPRA_AHEAD": "off"})
            expect("  switched off", (code, str(text.count("__builtin_prefetch"))), "0")


def loops_that_make_nodes_clear_the_stack(d):
    """An old address on the stack may keep one object longer than needed, but for a node that means all that were made after it (effects/regions.rs, Sweeps)."""
    for name, text, least in (
        ("a class that leads to itself", "class A:\n    def __init__(self, n: A?): self.n = n\nx: A? = None\nfor i in range(1000): x = A(x)\nprint(x is None)\n", 1),
        ("through another class and a list", "class B:\n    def __init__(self): self.v: list[A] = []\nclass A:\n    def __init__(self, b: B): self.b = b\n"
            "b = B()\nfor i in range(1000): b.v.append(A(b))\nprint(len(b.v))\n", 1),
        ("through a class that derives from it", "class A:\n    def __init__(self): self.k = 1\nclass B(A):\n    def __init__(self, a: A):\n        super().__init__()\n        self.a = a\n"
            "x = A()\nfor i in range(1000): x = B(x)\nprint(x.k)\n", 1),
        ("an enum", "enum L:\n    End\n    Item(n: int, rest: L)\nx = L.End\nfor i in range(1000): x = L.Item(i, x)\nprint(1)\n", 1),
        ("in a function that the loop calls", "class A:\n    def __init__(self, n: A?): self.n = n\ndef f(x: A?) -> A: return A(x)\nx: A? = None\ni = 0\nwhile i < 1000:\n    x = f(x)\n    i += 1\nprint(x is None)\n", 1),
        ("no nodes", "class A:\n    def __init__(self, n: int, s: str): self.n, self.s = n, s\nv = [A(i, str(i)) for i in range(1000)]\nd = {}\nfor a in v: d[a.s] = [a]\nprint(len(d))\n", 0),
    ):
        write(d, a_dot_cyp=text)
        code, c = run("build", "--emit-c", "a.cyp", cwd=d); n = c.count("cy_sweep_stack();")
        expect("the stack is cleared: " + name, (code, str(n >= 1 if least else n)), "True" if least else "0")
        code, got = run("run", "a.cyp", cwd=d); expect("  it runs", (code, "" if code == 0 else got[:300]), "")


def threads_share_a_loop(d):
    """A block of the card shares a loop between its threads when they surely write different places, also behind quotients and rests of a shifted variable."""
    text = (ROOT / "tests/std/test_gpu_blocks.cyp").read_text(encoding="utf-8"); names = ["turned", "turned_in_goes", "turned_from", "turned_unknown"]
    write(d, a_dot_cyp="import gpu\n" + text[text.index("# A quotient and a rest of t + s"):text.index('test "quotients and rests')] + "".join(f"{f}(gpu.zeros(2048), gpu.zeros(2048))\n" for f in names))
    code, got = run("check", "a.cyp", cwd=d, env={"CYPRA_GPU_SHOW": "1"})
    expect("which loops stay with one thread", (code, str(sorted({l.split()[1] for l in got.splitlines() if ": one thread for an iteration" in l}))), "['turned_unknown']")


def calls_of_an_error_again(d):
    # addr2line for Windows sometimes answers without some of the inlined functions. This one does so for sure, the first time or always
    real = shutil.which("addr2line")
    if not real or os.sep in os.environ.get("CYPRA_CC", ""): return print("left out: calls_of_an_error_again needs addr2line in the PATH")
    write(d, tool__liar_dot_c=r"""#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int n, char** v) {
  static char cmd[60000], line[4000][600]; int k = 0, at[4000], m = 0, asked = 0; const char* log = getenv("LIAR_LOG");
  FILE* f = fopen(log, "rb"); if (f) { while (fgetc(f) != EOF) asked++; fclose(f); }
  f = fopen(log, "ab"); fputc('x', f); fclose(f);
  strcat(cmd, WIN ? "\"\"" : "\""); strcat(cmd, REAL); strcat(cmd, "\"");
  for (int i = 1; i < n; i++) { strcat(cmd, " \""); strcat(cmd, v[i]); strcat(cmd, "\""); }
  if (WIN) strcat(cmd, "\"");
  FILE* p = popen(cmd, "r"); while (k < 4000 && fgets(line[k], 600, p)) { if (strstr(line[k], "@program:")) at[m++] = k; k++; }
  pclose(p); const int lie = m > 2 && asked < atoi(getenv("LIES"));                 /* the name of the third with the place of the first; the second and the third are gone */
  for (int i = 0; i < k; i++) { if (lie && i == at[0] - 1) { fputs(line[at[2] - 1], stdout); continue; } if (lie && i > at[0] && i <= at[2]) continue; fputs(line[i], stdout); }
}
""")
    fake = d / "tool" / ("addr2line.exe" if os.name == "nt" else "addr2line"); r = subprocess.run([os.environ.get("CYPRA_CC", "gcc"), "-w", "-O1", f'-DREAL="{pathlib.Path(real).as_posix()}"', f"-DWIN={int(os.name == 'nt')}", str(d / "tool/liar.c"), "-o", str(fake)], capture_output=True, text=True)
    if r.returncode: return expect("a false addr2line can be built", (1, r.stderr), "")
    write(d, a_dot_cyp="class A:\n    def __init__(self):\n        self.go()\n    def go(self): pass\nclass B(A):\n    s: str\n    def __init__(self):\n        super().__init__()\n        self.s = 'a'\n    def go(self): print(self.s + '!')\nB()\n")
    want = "called from A.__init__ (a.cyp:3)\ncalled from B.__init__ (a.cyp:8)\ncalled from <main> (a.cyp:11)"
    for lies, asked in ((0, "x"), (1, "xx"), (3, "xxxx")):
        log = d / f"log{lies}"; code, got = run("run", "a.cyp", cwd=d, env={"PATH": f"{d / 'tool'}{os.pathsep}{os.environ['PATH']}", "LIAR_LOG": str(log), "LIES": str(lies)})
        expect(f"calls of an error, {lies} incomplete answers", (code, "\n".join(got.splitlines()[-3:])), want, 1)
        if os.name != "nt" or lies: expect(f"how often it was asked, {lies} incomplete answers", (0, str(len(log.read_text()) >= len(asked) and len(log.read_text()) <= 5)), "True")
    log = d / "always"; code, got = run("run", "a.cyp", cwd=d, env={"PATH": f"{d / 'tool'}{os.pathsep}{os.environ['PATH']}", "LIAR_LOG": str(log), "LIES": "99"})
    expect("it is not asked for ever", (code, f"{len(log.read_text())} {got.count('called from <main>')}"), "5 1", 1)


def home_with_other_letters(d):
    # GCC for Windows opens only names in the ANSI code page. In a home like this one lie the cache, the temporary folder of GCC and the program
    home = d / "علي 日本"; (home / "Temp").mkdir(parents=True); write(home, a_dot_cyp='extern "n.h" def n() -> int\nprint("علي", n())\n', n_dot_h="static i64 n(void) { return 7; }\n")
    env = {"CYPRA_CACHE": str(home / "cache"), "TMP": str(home / "Temp"), "TEMP": str(home / "Temp"), "TMPDIR": str(home / "Temp")}
    expect("run in a home with other letters", run("run", "a.cyp", cwd=home, env=env), "علي 7")
    code, got = run("build", "a.cyp", cwd=home, env=env); expect("build there", (code, str(any(home.glob("a.exe" if os.name == "nt" else "a")))), "True")


for test in [full_cache, loops_that_make_nodes_clear_the_stack, threads_share_a_loop, loops_in_lanes, lanes_elsewhere, blocks_take_vectors, small_functions_stay_with_their_loop, fetched_ahead, python_callbacks, forms_of_loops, reasons_of_loops, versions_for_processors, versions_for_floats, explained_loops, only_changed_files, explained_classes, optimisations_are_there, calls_of_an_error, calls_of_an_error_again, home_with_other_letters, library_of_another_compiler, thread_limit, header_changes, header_of_module, header_named_like_ours, header_of_library, arrays_in_one_loop, special_instructions]:
    if PART in test.__name__:
        with tempfile.TemporaryDirectory() as t:
            test(pathlib.Path(t).resolve())
print("all passed" if not failures else f"{failures} failed")
sys.exit(failures > 0)
