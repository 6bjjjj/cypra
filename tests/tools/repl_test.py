#!/usr/bin/env python3
"""Tests of `cypra repl`. Usage: python tests/tools/repl_test.py [path to cypra]"""
import os, pathlib, subprocess, sys, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
CYPRA = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))

# (input, output); "!" starts text expected on standard error
SESSIONS = {
    "values, definitions and errors": [
        ("x = 5", ""),
        ("x + 1", "6\n"),
        ("def add(a, b=1):\n    return a + b\n", ""),
        ("add(x)", "6\n"),
        ("add(1.5, 2)", "3.5\n"),
        ("xs = [1, 2, 3]", ""),
        ("xs.append(4)", ""),
        ("xs", "[1, 2, 3, 4]\n"),
        ('print("سلام", x); x * 2', "سلام 5\n10\n"),
        ("1/0", "!<input 10>:1:1:\n    1/0\n    ^\nZeroDivisionError: division by zero\n"),
        ("y = undefined", "!<input 11>:1:5: error: 'undefined' is not defined\n 1 | y = undefined\n         ^^^^^^^^^\n"),
        ("xs", "[1, 2, 3, 4]\n"),
        (":type xs", "list[int]\n"),
        (":type add(1.5)", "float\n"),
        ("for i in range(2):\n    print(\"i\", i)\n", "i 0\ni 1\n"),
        ("def add(a, b=1):\n    return a * 100 + b", ""),
        ("add(x)", "501\n"),
        ('"text"', "'text'\n"),
        ("1 +", "!<input 17>:1:4: error: expected an expression but found end of line\n 1 | 1 +\n        ^\n"),
        ("None", "None\n"),
        ('{"a": [1, 2]}', "{'a': [1, 2]}\n"),
        ("if x > 3:\n    print(\"big\")\n\n    print(\"still\")\nelse:\n    print(\"small\")", "big\nstill\n"),
        ("class P:\n    n: int\n    def twice(self): return self.n * 2", ""),
        ("p = P(4)", ""),
        ("p", "P(n=4)\n"),
        ("p.twice()", "8\n"),
        ("def boom(a):\n    return [1][a]", ""),
        ("boom(3)", "!<input 25>:2:12:\n    return [1][a]\n           ^\nIndexError: list index out of range (index 3, length 1)\n"),
        ("import math", ""),
        ("math.floor(2.5)", "2\n"),
        ("عدد = 3; عدد * 2", "6\n"),
        ("x = \"now a text\"", ""),
        ("x", "'now a text'\n"),
        (":undo", ""),
        ("x", "5\n"),
        ("s = \"\"\"a\nb\"\"\"", ""),
        ("s", "'a\\nb'\n"),
        ("(1 +\n 2)", "3\n"),
        ("def main(): print(\"not by itself\")", ""),
        ("print(\"no newline\", end=\"\")", "no newline\n"),
        ("eprint(\"to stderr\")", "!to stderr\n"),
        ("for i in range():\n    print(i)", "!<input 39>:1:10: error: range() takes 1 to 3 arguments, but 0 given\n 1 | for i in range():\n              ^^^^^^^\n"),
        ("import os\nos.no_such_thing", "!<input 41>:1:1: error: module 'os' has no 'no_such_thing'\n 1 | os.no_such_thing\n     ^^^^^^^^^^^^^^^^\n"),
        ("exit()", ""),
    ],
    "input() is answered once": [
        ("name = input(\"name? \")\nAhmed", "name? "),
        ("def ask(): return int(input())", ""),
        ("n = ask() + ask()\n20\n22", ""),
        ("n", "42\n"),
        ("name.upper()", "'AHMED'\n"),
        ("f\"{input('again? ')}!\"\nyes", "again? 'yes!'\n"),
        ("n + 1", "43\n"),
        ("import sys\nexit(3)", ""),
    ],
}
STATUS = {"values, definitions and errors": 0, "input() is answered once": 3}


def main():
    failures = 0
    env = dict(os.environ)
    env.setdefault("CYPRA_STD", str(ROOT / "std"))
    for name, steps in SESSIONS.items():
        text = "".join(s + "\n" for s, _ in steps)
        with tempfile.TemporaryDirectory() as tmp:
            t = time.time()
            p = subprocess.run([CYPRA, "repl"], input=text.encode(), capture_output=True, env=env, cwd=tmp, timeout=600)
            t = time.time() - t
        want = "".join(o for _, o in steps if not o.startswith("!"))
        want_err = "".join(o[1:] for _, o in steps if o.startswith("!"))
        got, got_err = (b.decode().replace("\r\n", "\n") for b in (p.stdout, p.stderr))
        got_err = got_err.replace("cypra: preparing the runtime (first run only)...\n", "")
        ok = got == want and got_err == want_err and p.returncode == STATUS[name]
        print(f"{'ok  ' if ok else 'FAIL'} {name} ({len(steps)} inputs, {t:.1f} s)")
        if not ok:
            failures += 1
            for w, g, what in ((want, got, "stdout"), (want_err, got_err, "stderr")):
                if w != g:
                    print(f"--- expected {what}\n{w}--- got\n{g}---")
            print("status", p.returncode)
    return failures > 0


sys.exit(main())
