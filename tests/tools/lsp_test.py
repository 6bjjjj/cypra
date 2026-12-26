#!/usr/bin/env python3
"""Tests of `cypra lsp`. Usage: python tests/tools/lsp_test.py [path to cypra] [--worker]

With --worker the process that survives crashes of the compiler is left out, to find what crashes it.

Starts one server, plays the part of an editor and compares the answers.
"""
import json, os, pathlib, queue, subprocess, sys, tempfile, threading, time

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = pathlib.Path(__file__).resolve().parents[2]
CYPRA = os.path.abspath(ARGS[0] if ARGS else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
SECONDS = float(os.environ.get("FUZZ_SECONDS", 12))
failures = []


def check(name, ok, got=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f"\n     got: {got!r}"))
    if not ok:
        failures.append(name)


class Client:
    def __init__(self):
        env = dict(os.environ)
        env.setdefault("CYPRA_STD", str(ROOT / "std"))
        self.p = subprocess.Popen([CYPRA, "lsp"] + [a for a in sys.argv[1:] if a.startswith("--")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
        self.id = 0
        self.last = ""
        self.answers = {}
        self.diags = {}
        self.inbox = queue.Queue()
        threading.Thread(target=self.reader, daemon=True).start()

    def kill_worker(self):
        if os.name == "nt":
            q = f"Get-CimInstance Win32_Process -Filter 'ParentProcessId={self.p.pid}' | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force }}"
            subprocess.run(["powershell", "-NoProfile", "-Command", q], check=True, timeout=120)
        else:
            subprocess.run(["pkill", "-KILL", "-P", str(self.p.pid)], check=True)

    def reader(self):
        f = self.p.stdout
        while True:
            n = None
            while True:
                l = f.readline()
                if not l:
                    self.inbox.put(None)
                    return
                if l in (b"\r\n", b"\n"):
                    break
                if l.lower().startswith(b"content-length:"):
                    n = int(l.split(b":")[1])
            self.inbox.put(json.loads(f.read(n)))

    def send(self, **m):
        b = json.dumps(dict(jsonrpc="2.0", **m), ensure_ascii=False).encode()
        self.p.stdin.write(b"Content-Length: %d\r\n\r\n" % len(b) + b)
        self.p.stdin.flush()

    def notify(self, method, params):
        self.send(method=method, params=params)

    def pump(self, until, timeout=60):
        end = time.time() + timeout
        while not until():
            m = self.inbox.get(timeout=max(0.01, end - time.time()))
            if m is None:
                crash = os.path.join(tempfile.gettempdir(), "lsp_crash.cyp")
                pathlib.Path(crash).write_text(self.last, encoding="utf-8")
                raise SystemExit(f"the server stopped while it had this text: {crash}")
            if "id" in m:
                self.answers[m["id"]] = m
            elif m.get("method") == "textDocument/publishDiagnostics":
                self.diags.setdefault(m["params"]["uri"], []).append(m["params"])

    def ask(self, method, params):
        self.id += 1
        i = self.id
        self.send(id=i, method=method, params=params)
        self.pump(lambda: i in self.answers)
        return self.answers.pop(i)

    def request(self, method, params):
        a = self.ask(method, params)
        if "error" in a:
            raise SystemExit(f"{method}: {a['error']}")
        return a["result"]


class File:
    """A document whose text marks positions with «name»; the marks are removed before it is sent."""

    def __init__(self, c, path, text):
        self.c, self.path, self.version = c, path, 1
        self.uri = pathlib.Path(path).resolve().as_uri()
        self.set(text)
        c.notify("textDocument/didOpen", {"textDocument": {"uri": self.uri, "languageId": "cypra", "version": 1, "text": self.text}})

    def set(self, text):
        self.at = {}
        out, line, col = [], 0, 0
        i = 0
        while i < len(text):
            if text[i] == "«":
                j = text.index("»", i)
                self.at[text[i + 1:j]] = {"line": line, "character": col}
                i = j + 1
                continue
            out.append(text[i])
            if text[i] == "\n":
                line, col = line + 1, 0
            else:
                col += len(text[i].encode("utf-16-le")) // 2
            i += 1
        self.text = "".join(out)

    def change(self, text):
        self.set(text)
        self.version += 1
        self.c.last = self.text
        self.c.notify("textDocument/didChange", {"textDocument": {"uri": self.uri, "version": self.version}, "contentChanges": [{"text": self.text}]})

    def where(self, mark):
        return {"textDocument": {"uri": self.uri}, "position": self.at[mark]}

    def hover(self, mark):
        r = self.c.request("textDocument/hover", self.where(mark))
        return r["contents"]["value"] if r else None

    def define(self, mark):
        r = self.c.request("textDocument/definition", self.where(mark))
        return (os.path.basename(r["uri"]), r["range"]["start"]["line"], r["range"]["start"]["character"]) if r else None

    def complete(self, mark):
        r = self.c.request("textDocument/completion", self.where(mark))
        items = r["items"] if isinstance(r, dict) else r
        return {i["label"]: i.get("detail", "") for i in items}

    def diagnostics(self):
        """Those published for the current version."""
        have = lambda: any(d.get("version") == self.version for d in self.c.diags.get(self.uri, []))
        self.c.pump(have)
        return [d for d in self.c.diags[self.uri] if d.get("version") == self.version][-1]["diagnostics"]


MAIN = '''# The main file, 日本
import geometry
import «imath»math
from geometry import area as size, «impPoint»Point

# Adds two things.
def «defadd»add(«pa»a, b=1):
    «tot»total = «usea»a + b
    return «usetot»total

def shout(s: str) -> str:
    """Upper case with a bang."""
    return s.«upper»upper() + "!"

class Animal:
    name: str
    legs: int = 4
    def speak(self) -> str: return "..."

class Dog(Animal):
    tricks: list[str] = []
    def speak(self): return f"{self.«fname»name} {«fself»self.legs}"
    def learn(self, t: str):
        self.«tricks»tricks.«append»append(t)

enum Shape:
    Circle(r: float)
    Empty

def measure(s: Shape) -> float:
    match s:
        case «circ»Circle(r): return «capr»r * math.«mpi»pi
        case Empty: return 0.0

x = «calladd»add(1, 2)
y = add(1.5)
d = Dog("Rex")
print(d.«speak»speak(), x, «usey»y, shout("a"))
عدد = 5
print("😀", «arabic»عدد)
p = Point(1, 2)
print(p.«px»x, geometry.«garea»area(2, 3), size(1, 1))
maybe: Dog? = d
if maybe is not None:
    print(«narrow»maybe.name)
print([«comp»q * 2 for q in range(3)], measure(Shape.«variant»Circle(1.0)))
def never(z):
    return «unk»z
for i, w in enumerate(["a"]):
    print(«loopi»i, «loopw»w, len(«lenarg»w))
'''

GEOMETRY = '''# Shapes in the plane.
struct Point:
    x: float
    y: float

def area(w, h):
    return w * h
'''


def main():
    c = Client()
    r = c.request("initialize", {"processId": None, "rootUri": None, "capabilities": {}})
    check("initialize", r["capabilities"]["hoverProvider"] is True, r)
    c.notify("initialized", {})
    with tempfile.TemporaryDirectory() as tmp:
        dir = pathlib.Path(tmp) / "größe 日本 x"
        dir.mkdir()
        (dir / "geometry.cyp").write_text(GEOMETRY, encoding="utf-8")
        f = File(c, dir / "main.cyp", MAIN)
        check("no diagnostics for a correct file", f.diagnostics() == [], f.diagnostics())

        def hover(mark, *parts):
            h = f.hover(mark)
            check(f"hover {mark}", h is not None and all(p in h for p in parts), h)

        hover("defadd", "def add(", "Adds two things", "(int, int) -> int", "(float, int) -> float")
        hover("calladd", "def add(a: int, b: int = 1) -> int")
        hover("pa", "a: int", "float", "parameter")
        hover("usea", "a: int")
        hover("tot", "total: int")
        hover("usetot", "total: int")
        hover("upper", "upper() -> str")
        hover("fname", "name: str", "field of Dog")
        hover("fself", "self: Dog")
        hover("tricks", "tricks: list[str]")
        hover("append", "append(item: str)")
        hover("circ", "Shape.Circle(r: float)")
        hover("capr", "r: float")
        hover("mpi", "pi: float")
        hover("speak", "def Dog.speak() -> str")
        hover("usey", "y: float")
        hover("arabic", "عدد: int")
        hover("px", "x: float", "field of Point")
        hover("garea", "def area(w: int, h: int) -> int")
        hover("narrow", "maybe: Dog\n")
        hover("comp", "q: int")
        hover("variant", "Shape.Circle(r: float)")
        hover("unk", "z", "not known")
        hover("loopi", "i: int")
        hover("loopw", "w: str")
        hover("impPoint", "struct Point", "x: float")
        hover("imath", "module math")

        def define(mark, want):
            got = f.define(mark)
            check(f"definition {mark}", got == want, got)

        define("calladd", ("main.cyp", 6, 4))
        define("usea", ("main.cyp", 6, 8))
        define("usetot", ("main.cyp", 7, 4))
        define("fname", ("main.cyp", 15, 4))
        define("speak", ("main.cyp", 21, 8))
        define("circ", ("main.cyp", 26, 4))
        define("capr", ("main.cyp", 31, 20))
        define("garea", ("geometry.cyp", 5, 4))
        define("px", ("geometry.cyp", 2, 4))
        define("impPoint", ("geometry.cyp", 1, 7))
        define("arabic", ("main.cyp", 38, 0))
        define("loopw", ("main.cyp", 48, 7))
        got = f.define("mpi")
        check("definition in the standard library", got is not None and got[0] == "math.cyp", got)

        s = c.request("textDocument/documentSymbol", {"textDocument": {"uri": f.uri}})
        names = [x["name"] for x in s]
        check("symbols", names[:6] == ["add", "shout", "Animal", "Dog", "Shape", "measure"] and "عدد" in names, names)
        dog = s[3]
        check("symbol children", [x["name"] for x in dog["children"]] == ["tricks", "speak", "learn"], dog)
        check("symbol range", (dog["range"]["start"]["line"], dog["range"]["end"]["line"]) == (19, 23), dog["range"])

        refs = c.request("textDocument/references", {**f.where("usetot"), "context": {"includeDeclaration": True}})
        check("references", sorted(r["range"]["start"]["line"] for r in refs) == [7, 8], refs)
        hints = c.request("textDocument/inlayHint", {"textDocument": {"uri": f.uri}, "range": {"start": {"line": 34, "character": 0}, "end": {"line": 36, "character": 0}}})
        check("inlay hints", [(h["position"]["line"], h["label"]) for h in hints] == [(34, ": int"), (35, ": float"), (36, ": Dog")], hints)
        h = c.request("textDocument/signatureHelp", {"textDocument": {"uri": f.uri}, "position": {"line": 34, "character": 11}})
        check("signature help", h and h["signatures"][0]["label"].startswith("add(a") and h["activeParameter"] == 1, h)

        f.change("""class Box[T]:
    item: «tp»T
    @«deco»staticmethod
    def make(): return 1
    def open(self): return self.item

class Node:
    val: int
    next: Node? = None

def template(z):
    b = Node(1)
    b.«viactor»val
    return b.«ctorm»
""")
        hover("tp", "type parameter")
        hover("deco", "without `self`")
        hover("viactor", "val: int", "field of Node")
        got = f.complete("ctorm")
        check("members of a variable in a template", {"val", "next"} == set(got), got)
        f.change("class Node:\n    val: int\ndef find(n: Node?) -> Node?: return n\nq: Node? = Node(1)\nprint(find(q)?.«safe»val, q!.«bang»val)\n")
        hover("safe", "val: int?", "field of Node")
        hover("bang", "val: int", "field of Node")

        # ------------------------------------------------------------ errors
        f.change('x = 1\nprint("😀😀" + x)\ny = undefined_name\nz: int = "s"\n\ndef f(a: int) -> int:\n    b = a.foo\n    return b\nprint(f(1))\n')
        d = f.diagnostics()
        lines = [e["range"]["start"]["line"] for e in d]
        check("several errors at once", lines == [1, 2, 3, 6], [(e["message"], e["range"]) for e in d])
        check("range in UTF-16 units", d and d[0]["range"]["start"]["character"] in (6, 15), d[:1])
        f.change("import geometry\nprint(geometry.nothing)\n")
        d = f.diagnostics()
        check("one error", len(d) == 1 and d[0]["range"]["start"] == {"line": 1, "character": 6}, d)

        # ------------------------------------------------------------ incomplete code
        head = MAIN.replace("«", "<").replace("»", ">")
        import re
        head = re.sub(r"<\w+>(?=\w)", "", head)

        def at_end(line):
            f.change(head + line + "\nprint(x)\n")
            return f.complete("m")

        got = at_end("d.«m»")
        check("members of an object", {"name", "legs", "tricks", "speak", "learn"} <= set(got) and got["name"] == "str" and "upper" not in got, got)
        check("diagnostics while typing", len(f.diagnostics()) == 1, f.diagnostics())
        got = at_end("d.tr«m»")
        check("members with a prefix", "tricks" in got, got)
        got = at_end("print(d.name.«m»")
        check("members inside an open call", "upper" in got and "append" not in got, got)
        got = at_end("math.«m»")
        check("members of a module", "sqrt" in got and got.get("pi") == "float" and "__builtin_floor" not in got, got)
        got = at_end("Shape.«m»")
        check("variants", {"Circle", "Empty"} <= set(got), got)
        got = at_end("r = [k.«m» for k in ['a']]")
        check("members in a comprehension", "upper" in got, got)
        got = at_end("add(1, 2).«m»")
        check("members of a call result", "bit_length" in got, got)
        got = at_end("d.tricks.«m»")
        check("members with type arguments", got.get("append") == "append(item: str)", got.get("append"))
        got = at_end("from geometry import «m»")
        check("names to import", {"Point", "area"} <= set(got), got)
        got = at_end("import «m»")
        check("modules", {"geometry", "math"} <= set(got) and "prelude" not in got, got)
        got = at_end("pri«m»")
        check("names", {"print", "add", "Dog", "math", "عدد", "while", "ValueError", "x"} <= set(got), sorted(got))
        got = at_end('s = "d.«m»"')
        check("nothing inside a string", got == {}, got)
        got = at_end('s = f"{d.«m»}"')
        check("members in an f-string", "name" in got, got)
        f.change("class A:\n    n: int\n    def go(self, q):\n        k = 3\n        self.«m»\n\ndef g(only_g):\n    inner = 1\n    «i»\n")
        got = f.complete("m")
        check("members of self in a method that is never called", {"n", "go"} <= set(got), got)
        got = f.complete("i")
        check("locals in scope", {"inner", "only_g", "A"} <= set(got) and "k" not in got, sorted(got))

        # ------------------------------------------------------------ formatting
        f.change("x=1\ndef f( a,b ) :\n  return a+b\nprint( f(1,2) )\n")
        e = c.request("textDocument/formatting", {"textDocument": {"uri": f.uri}, "options": {"tabSize": 4, "insertSpaces": True}})
        text = f.text.split("\n")
        for x in e:
            a, b = x["range"]["start"], x["range"]["end"]
            whole = "\n".join(text)
            pos = lambda p: sum(len(l) + 1 for l in text[:p["line"]]) + p["character"]
            text = (whole[:pos(a)] + x["newText"] + whole[pos(b):]).split("\n")
        check("formatting", "\n".join(text) == "x = 1\ndef f(a, b):\n    return a + b\nprint(f(1, 2))\n", e)
        f.change("def f(:\n")
        check("formatting broken code changes nothing", c.request("textDocument/formatting", {"textDocument": {"uri": f.uri}, "options": {}}) is None)

        # ------------------------------------------------------------ it must survive anything
        import random
        rnd = random.Random(7)
        n = 0
        t0 = time.time()
        worst = 0.0
        bad = []
        while time.time() - t0 < SECONDS:
            cut = rnd.randrange(len(head))
            kind = rnd.randrange(3)
            t = head[:cut] if kind == 0 else head[:cut] + head[cut + rnd.randrange(1, 30):] if kind == 1 else head[:cut] + rnd.choice(["(", '"', '"""', ":", ".", "def ", "class", "\n    ", "{", "f\"{", "match x:", "\t", "؛", "\\"]) + head[cut:]
            f.change(t)
            l = min(cut, len(t)) and t[:cut].count("\n")
            col = len(t[:cut].split("\n")[-1].encode("utf-16-le")) // 2
            where = {"textDocument": {"uri": f.uri}, "position": {"line": l, "character": col}}
            t1 = time.time()
            for method in ("hover", "completion", "definition", "documentSymbol", "signatureHelp"):
                c.request("textDocument/" + method, where)
            worst = max(worst, time.time() - t1)
            if any("internal error" in d["message"] for d in c.diags[f.uri][-1]["diagnostics"]):
                name = os.path.join(tempfile.gettempdir(), f"lsp_internal_{len(bad)}.cyp")
                pathlib.Path(name).write_text(f.text, encoding="utf-8")
                bad.append(name)
            n += 1
        check(f"{n} damaged files (slowest round {worst * 1000:.0f} ms)", not bad, bad[:3])
        crashes = [p for v in c.diags.values() for p in v for d in p["diagnostics"] if "compiler crashed" in d["message"]]
        print(f"     the compiler crashed on {len(crashes)} of them")
        f.change("for i in range():\n    print(i)\nx = 5\n«k»x\n")
        check("a call that is being typed", "x: int" in (f.hover("k") or "") and "range() takes" in f.diagnostics()[0]["message"], f.diagnostics())
        if "--worker" not in sys.argv:
            # The worker is killed from outside: the first process must go on with a new one.
            c.kill_worker()
            check("a new worker", "x: int" in (f.hover("k") or "") or f.change("x = 5\n«k»x\n") or "x: int" in f.hover("k"), f.hover("k"))

        a = c.ask("textDocument/unknown", {})
        check("unknown request", a.get("error", {}).get("code") == -32601, a)
        c.notify("textDocument/didClose", {"textDocument": {"uri": f.uri}})
        c.request("shutdown", None)
        c.notify("exit", None)
        check("exit status", c.p.wait(30) == 0, c.p.returncode)
    print(f"{len(failures)} failure(s)")
    return len(failures) > 0


if __name__ == "__main__":
    sys.exit(main())
