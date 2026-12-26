#!/usr/bin/env python3
"""Tests of `cypra fmt` on every .cyp file of the repository. Usage: python tests/tools/fmt_test.py [path to cypra]

The files themselves are not changed: copies are formatted, once as they are and once with their layout damaged.
`cypra fmt` itself refuses results whose tokens, comments or syntax tree differ, or that are not stable.
"""
import os, pathlib, random, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
CYPRA = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
failures = 0


def check(name, ok, got=""):
    global failures
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f"\n{got}"))
    failures += not ok


def fmt(*args, **kw):
    return subprocess.run([CYPRA, "fmt", *map(str, args)], capture_output=True, encoding="utf-8", timeout=300, **kw)


def damage(text, rnd):
    """Other white space with the same meaning; lines with quotes or comments keep their inner spaces."""
    out = []
    for l in text.split("\n"):
        body = l.lstrip(" ")
        ind = len(l) - len(body)
        if not re.search(r"[\"'#\\]", body):
            body = re.sub(r"(?<=[\w)\]]) ([-+*/%<>=|&^]+) (?=[\w(\[])", lambda m: rnd.choice([m[0], "  " + m[1] + "   ", m[0]]), body)
            body = re.sub(r", ", lambda m: rnd.choice([",", " ,  ", ", "]), body)
            body += rnd.choice(["", "", "  ", "\t"])
        # every level becomes 3 spaces; alignment inside brackets is free
        out.append(" " * (ind // 4 * 3 + ind % 4) + body)
        if not body and rnd.random() < 0.3:
            out.extend([""] * 4)
    return "\n".join(out)


def main():
    files = [p for d in ("std", "tests", "examples", "bench") for p in sorted((ROOT / d).rglob("*.cyp")) if p.parent.name not in ("regress", "reject")]  # those contain errors on purpose
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        for kind in ("as they are", "damaged"):
            rnd = random.Random(1)
            d = tmp / kind.replace(" ", "_")
            for i, p in enumerate(files):
                t = p.read_text(encoding="utf-8")
                if kind == "damaged" and '"""' in t:
                    continue  # indentation inside strings matters
                q = d / f"{i:03}_{p.name}"
                q.parent.mkdir(exist_ok=True)
                q.write_text(damage(t, rnd) if kind == "damaged" else t, encoding="utf-8", newline="\n")
            r = fmt(d)
            check(f"{len(files)} files {kind}", r.returncode == 0 and r.stderr == "", r.stderr)
            again = fmt("--check", d)
            check(f"formatted files are formatted ({kind})", again.returncode == 0 and again.stdout == "", again.stdout + again.stderr)
            long = [q.name for q in d.iterdir() if re.search(r"[ \t]+$|\n\n\n\n|\t", re.sub(r"\"\"\".*?\"\"\"|\".*?\"|'.*?'", "S", q.read_text(encoding="utf-8"), flags=re.S), re.M)]
            check(f"no trailing space, tabs or long gaps ({kind})", not long, long)
        bad = tmp / "bad.cyp"
        bad.write_text("x=1\ndef f(:\n", encoding="utf-8")
        r = fmt(bad)
        check("a syntax error leaves the file alone", r.returncode == 2 and "bad.cyp:2:6: error" in r.stderr and bad.read_text() == "x=1\ndef f(:\n", r.stderr)
        r = fmt("--check", "-", input="عدد  =  5 # 五\n")
        check("--check reports", r.returncode == 1 and "would reformat -" in r.stdout, r.stdout + r.stderr)
        r = fmt("-", input="عدد  =  5 # 五\nprint( عدد,'é 😀  ' )")
        check("standard input, Unicode", r.stdout == "عدد = 5  # 五\nprint(عدد, 'é 😀  ')\n", r.stdout + r.stderr)
    print(f"{failures} failure(s)")
    return failures > 0


sys.exit(main())
