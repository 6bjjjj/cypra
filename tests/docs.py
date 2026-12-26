"""Tests the documentation. Usage: python tests/docs.py [filter ...] [-j N] [--cypra PATH] [--list]

Every fenced block marked `cypra` or `python` (highlighted by more viewers) in README.md, docs/*.md and tools/vscode/README.md
is a Cypra program. Words after the mark say what must happen; without any, the program must run and end with status 0:

  check          only `cypra check`                       test           `cypra test`, all tests must pass
  error          `cypra check` must reject it             raises         must run and end with another status than 0
  more           the block continues the one before it   file=a/b.cyp   a module that later blocks of the document import
  args=x,y       arguments of the program                input=a\\nb     what the program reads from its standard input

A following block marked `text` is the expected output. After `error` and `raises` its lines must occur in this order,
otherwise it must be the whole output. A line `...` stands for any number of lines. Programs are called program.cyp.
A filter is a part of "SPEC.md:120", the place of the block.

It also compares docs/LIBRARY.md with std/*.cyp and section 13 of docs/SPEC.md with the compiler: no public name may be
missing or invented (`ROUND_*` stands for all names that begin so). Links between the documents must lead to a file or a heading that exists.
"""
import concurrent.futures as cf, os, re, shutil, subprocess, sys, time, unicodedata
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parent.parent
args = sys.argv[1:]
def option(name, default):
    if name in args:
        i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return v
    return default
jobs = int(option("-j", max(2, (os.cpu_count() or 4) // 4)))
exe = "cypra.exe" if os.name == "nt" else "cypra"
cypra = str(Path(option("--cypra", os.environ.get("CYPRA", ROOT / "build/bin" / exe))).resolve())
filters = [a for a in args if not a.startswith("-")]
env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), PYTHONIOENCODING="utf-8", NO_COLOR="1")
work = ROOT / "build/docs_test"
DOCS = [ROOT / "README.md", *sorted((ROOT / "docs").glob("*.md")), ROOT / "tools/vscode/README.md"]

# ------------------------------------------------------------------------------------------------ programs
class Block:
    def __init__(self, doc, line, words, code):
        self.name = f"{doc.name}:{line}"
        self.mode, self.input, self.args, self.file, self.more, self.want = "run", "", [], None, False, None
        for w in words:
            k, eq, v = w.partition("=")
            if k == "input": self.input = v.replace("\\n", "\n")
            elif k == "args": self.args = v.split(",")
            elif k == "file": self.file = v
            elif k == "more": self.more = True
            elif k in ("check", "error", "raises", "test"): self.mode = k
            else: raise SystemExit(f"{self.name}: unknown word '{w}' after the fence")
        self.code = code
        self.modules = {}

def blocks(doc):
    out, modules, last, lines, i = [], {}, None, doc.read_text(encoding="utf-8").splitlines(), 0
    while i < len(lines):
        m = re.match(r"(\s*)```\s*(\S*)\s*(.*)$", lines[i])
        if not m: i += 1; continue
        start, body = i + 1, []
        i += 1
        while i < len(lines) and lines[i].strip() != "```":
            body.append(lines[i][len(m[1]):] if lines[i].startswith(m[1]) else lines[i].lstrip()); i += 1
        i += 1
        text = "\n".join(body) + "\n"
        if m[2] in ("cypra", "python"):
            b = Block(doc, start, m[3].split(), text)
            if b.file: modules[b.file] = text; continue
            if b.more: b.code = last.code + text
            b.modules = dict(modules)
            out.append(b)
            # a rejected program is not continued
            if b.mode != "error" or not last: last = b
        elif m[2] == "text" and out: out[-1].want = text
    return out

def matches(want, got, whole):
    w, g = want.rstrip().splitlines(), got.rstrip().splitlines()
    same = lambda a, b: a.rstrip() == b.rstrip()
    if not whole:                       # every line somewhere, in order
        k = 0
        for a in w:
            if a.strip() == "...": continue
            while k < len(g) and a.strip() not in g[k]: k += 1
            if k == len(g): return f"      missing: {a}"
            k += 1
        return None
    i = j = 0
    while i < len(w):
        if w[i].strip() == "...":
            i += 1
            if i == len(w): return None
            while j < len(g) and not same(w[i], g[j]): j += 1
            continue
        if j >= len(g) or not same(w[i], g[j]): break
        i += 1; j += 1
    if i == len(w) and j == len(g): return None
    return f"      expected: {w[i] if i < len(w) else '<end>'}\n      got:      {g[j] if j < len(g) else '<end>'}"

def run(b):
    d = work / re.sub(r"\W", "_", b.name)
    shutil.rmtree(d, ignore_errors=True)
    for n, text in {"program.cyp": b.code, **b.modules}.items():
        (d / n).parent.mkdir(parents=True, exist_ok=True)
        (d / n).write_text(text, encoding="utf-8", newline="\n")
    cmd = {"error": "check", "raises": "run"}.get(b.mode, b.mode)
    try:
        r = subprocess.run([cypra, cmd, "program.cyp", *b.args], cwd=d, input=b.input, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120, env=env)
    except subprocess.TimeoutExpired: return "timeout"
    out = "\n".join(l for l in (r.stdout + r.stderr).replace("\r", "").splitlines() if "preparing the runtime" not in l)
    fails = b.mode in ("error", "raises")
    if fails != (r.returncode != 0) or (b.mode == "raises" and "error:" in out and "program.cyp:" in out and not out.startswith("Traceback") and re.search(r"program\.cyp:\d+:\d+: error:", out)):
        return f"exit {r.returncode}\n      " + "\n      ".join(out.splitlines()[:12])
    if b.want is not None and b.mode != "check":
        p = matches(b.want, out, not fails)
        if p: return p + "\n      output:\n        " + "\n        ".join(out.splitlines()[:30])
    elif b.mode == "error": return "no expected message (add a text block)"

# ------------------------------------------------------------------------------------------------ names
KIND = r"(?:async\s+)?(def|class|struct|enum|trait|type)\s+(\w+)"
def public(path):
    """Top-level names of a module, and for its classes the names of fields, variants and methods."""
    names, members, cls, depth, base = {}, {}, None, 0, {}
    source = re.sub(r'(?s)""".*?"""', lambda m: '""' + "\n" * m[0].count("\n"), path.read_text(encoding="utf-8"))
    source = re.sub(r'(?m)^(\w+ = )"(?:[^"\\]|\\[\s\S])*"', lambda m: m[1] + '""' + "\n" * m[0].count("\n"), source)       # a text that continues on the next lines
    for l in source.splitlines():
        code = re.sub(r'"(\\.|[^"\\])*"', '""', l).split("#")[0]
        inside, depth = depth > 0, depth + sum(code.count(c) for c in "([{") - sum(code.count(c) for c in ")]}")
        if inside or not code.strip(): continue
        if l[0] != " ":
            cls = None
            m = re.match(rf'(extern\s+(?:""\s+)?)?{KIND}', code)
            if m and m[1]:                  # C functions are private, except in math
                if path.name == "math.cyp": names[m[3]] = m[2]
            elif m := re.match(KIND, code):
                if m[1] in ("class", "struct", "enum"):
                    cls = m[2]; members[cls] = set(); base[cls] = re.findall(r"\w+", (re.match(r"\s*(?:\[[^\]]*\])?\(([^)]*)\)", code[m.end():]) or [0, ""])[1])
                names[m[2]] = m[1]
            elif m := re.match(r"((?:\w+(?:\s*,\s*\w+)*\s*=\s*)+)", code):              # also `a, b = ...`
                for n in re.findall(r"\w+", m[1]): names[n] = "value"
        elif cls and l.startswith("    ") and l[4:5].strip():
            m = re.match(rf"\s+(?:{KIND}|(\w+)\s*(?::|\(|$|=))", code)
            if m and (n := m[2] or m[3]) and not n.startswith("_") and n != "pass": members[cls].add(n)
    for c in members:                                           # what a class has from a private one is its own
        for b in base[c]:
            if b.startswith("_") and b in members: members[c] |= members[b]
    members = {c: ms for c, ms in members.items() if not c.startswith("_")}
    if path.name == "os.cyp": names["path"] = "module"
    names = {n: k for n, k in names.items() if not n.startswith("_")}
    return names, members

def borrowed(path):
    """Classes that a module takes by name from a private module of std (time.struct_time comes from _timetuple): they may be documented as its own, with their members."""
    out = {}
    for source, names in re.findall(r"(?m)^from (_\w+) import ([\w, ]+)$", path.read_text(encoding="utf-8")):
        p = ROOT / "std" / f"{source}.cyp"
        if p.exists(): members = public(p)[1]; out.update({n: members[n] for n in re.split(r",\s*", names.strip()) if n in members})
    return out

def spans(text): return re.findall(r"`([^`\n]+)`", text)

def library():
    doc = ROOT / "docs/LIBRARY.md"
    if not doc.exists(): return ["docs/LIBRARY.md is missing"]
    bad, text = [], re.sub(r"(?ms)^```.*?^```$", "", doc.read_text(encoding="utf-8"))
    sections = {m[1]: m[2] for m in re.finditer(r"(?ms)^## `([\w.]+)`(.*?)(?=^## |\Z)", text)}
    files = {".".join(p.relative_to(ROOT / "std").with_suffix("").parts): p for p in sorted((ROOT / "std").rglob("*.cyp"))}
    files = {n: p for n, p in files.items() if not any(part.startswith("_") for part in n.split(".")) and n != "prelude"}
    for n in sorted(files.keys() - sections.keys()): bad.append(f"LIBRARY.md: no section for the module '{n}'")
    for n in sorted(sections.keys() - files.keys()): bad.append(f"LIBRARY.md: '{n}' is not a module of std/")
    for mod in sorted(files.keys() & sections.keys()):
        names, members = public(files[mod])
        rows = [l.split("|")[1] for l in sections[mod].splitlines() if l.startswith("| ") and "`" in l.split("|")[1]]
        documented = {re.match(r"[\w.]*", s)[0] for r in rows for s in spans(r) if not re.fullmatch(r"\w+\*", s)}
        top = {s for s in documented if s and "." not in s}
        for family in {s[:-1] for r in rows for s in spans(r) if re.fullmatch(r"\w+\*", s)}:        # `Z_*` stands for all of them
            some = {n for n in names if n.startswith(family)}
            if not some: bad.append(f"LIBRARY.md: {mod}: there is no {family}*")
            top |= some
        taken = {c: ms for c, ms in borrowed(files[mod]).items() if c in top}
        members = {**members, **taken}
        words = {w for s in spans(sections[mod]) for w in re.findall(r"\w+", s)}
        for n in sorted(names.keys() - top): bad.append(f"LIBRARY.md: {mod}.{n} is missing")
        for n in sorted(top - names.keys() - taken.keys()): bad.append(f"LIBRARY.md: {mod}.{n} does not exist")
        for c, ms in members.items():
            for m in sorted(ms - words): bad.append(f"LIBRARY.md: {mod}.{c}.{m} is missing")
        every = set().union(*members.values()) if members else set()
        for s in documented:
            if "." in s:
                c, _, m = s.rpartition(".")
                if m and m not in (members.get(c, set()) if c else every): bad.append(f"LIBRARY.md: {mod}: {s} does not exist")
        for r in sections[mod].splitlines():                    # method lists: "`.name(...)`"
            for s in spans(r):
                if (m := re.match(r"\.(\w+)", s)) and m[1] not in every: bad.append(f"LIBRARY.md: {mod}: .{m[1]} does not exist")
    return bad

def builtins():
    src = (ROOT / "compiler/src/check/builtins.rs").read_text(encoding="utf-8")
    spec = (ROOT / "docs/SPEC.md").read_text(encoding="utf-8")
    part = re.search(r"(?ms)^## 13\..*?(?=^## 14\.)", spec)
    prose = re.sub(r"(?ms)^```.*?^```$", "", part[0]).replace("\n", " ") if part else ""      # a code span may continue on the next line
    words = set(re.findall(r"\w+", " ".join(spans(prose))))
    known = re.findall(r'"(\w+)"', re.search(r"NAMES: &\[&str\] = &\[(.*?)\];", src, re.S)[1])
    methods = re.findall(r'"(\w+)"', re.search(r"fn method_names.*?\n\}", src, re.S)[0])
    numbers = {"f32", "f64", "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64"}
    bad = [f"SPEC.md, section 13: '{n}' is missing" for n in dict.fromkeys(known + methods) if n not in words | numbers and n[0] != "_"]
    exceptions = re.findall(r"(?m)^class (\w+)", (ROOT / "std/prelude.cyp").read_text(encoding="utf-8"))
    return bad + [f"SPEC.md: the class {e} is missing" for e in exceptions if e[0] != "_" and e not in spec]

def links():
    bad = []
    prose = {d: re.sub(r"(?ms)^```.*?^```$", "", d.read_text(encoding="utf-8")) for d in DOCS}
    keep = lambda c: c in " -_" or unicodedata.category(c)[0] in "LMN"
    anchors = {d.resolve(): {"".join(filter(keep, h.lower())).replace(" ", "-") for h in re.findall(r"(?m)^#+ (.*)$", t)} for d, t in prose.items()}
    for d, t in prose.items():
        for link in re.findall(r"\]\(([^)\s]+)\)", re.sub(r"`[^`\n]*`", "", t)):
            if "://" in link: continue
            path, _, anchor = link.partition("#")
            to = (d.parent / path).resolve() if path else d.resolve()
            if not to.exists(): bad.append(f"{d.name}: the link to {link} leads nowhere")
            elif anchor and anchor not in anchors.get(to, ()): bad.append(f"{d.name}: no heading for the link {link}")
    return bad

if __name__ == "__main__":
    start, bad = time.time(), 0
    todo = [b for d in DOCS for b in blocks(d) if not filters or any(f in b.name for f in filters)]
    if "--list" in args:
        for b in todo: print(b.name, b.mode, len(b.code.splitlines()))
        sys.exit()
    with cf.ThreadPoolExecutor(jobs) as pool:
        for b, problem in zip(todo, pool.map(run, todo)):
            if problem:
                bad += 1
                print(f"FAIL {b.name} ({b.mode}):\n{problem if problem.startswith('      ') else '      ' + problem}", flush=True)
    names = [] if filters else library() + builtins() + links()
    for n in names: print("FAIL", n)
    if not bad: shutil.rmtree(work, ignore_errors=True)
    print(f"{len(todo) - bad} of {len(todo)} programs passed, {len(names)} wrong names or links, in {time.time() - start:.0f} s")
    sys.exit(bool(bad or names))
