"""names.py: what a module of our std offers (read from its source), and which values fit a type"""
import ast, os, re
def file_of(std, m):
    for e in (".cyp", ".cyp"):
        p = os.path.join(std, *m.split(".")) + e
        if os.path.exists(p): return p
def split(s):               # at the commas outside of brackets and texts
    out, depth, cur, quote = [], 0, "", ""
    for i, c in enumerate(s):
        if quote: quote = "" if c == quote and s[i - 1] != "\\" else quote
        elif c in "\"'": quote = c
        elif c in "([{": depth += 1
        elif c in ")]}": depth -= 1
        if c == "," and not depth and not quote: out.append(cur.strip()); cur = ""
        else: cur += c
    return out + [cur.strip()] if cur.strip() else out
def cut(s, sep):            # the first `sep` outside of brackets and texts
    depth, quote = 0, ""
    for i, c in enumerate(s):
        if quote: quote = "" if c == quote and s[i - 1] != "\\" else quote
        elif c in "\"'": quote = c
        elif c in "([{": depth += 1
        elif c in ")]}": depth -= 1
        elif c == sep and not depth: return s[:i].strip(), s[i + 1:].strip()
    return s.strip(), None
def params(text):
    out, kind = [], ""
    for p in split(text):
        if p == "*": kind = "key"; continue
        if p == "/": out = [[a, "only", c, d] for a, b, c, d in out]; continue
        q, default = cut(p, "="); n, t = cut(q, ":")
        if n.startswith("**"): out.append([n[2:], "**", t or "", None])
        elif n.startswith("*"): out.append([n[1:], "*", t or "", None]); kind = "key"
        else: out.append([n, kind, t or "", default])
    return out
def closing(s, i):
    depth, quote = 0, ""
    while i < len(s):
        c = s[i]
        if quote: quote = "" if c == quote and s[i - 1] != "\\" else quote
        elif c in "\"'": quote = c
        elif c in "([{": depth += 1
        elif c in ")]}":
            depth -= 1
            if not depth: return i
        i += 1
    return len(s) - 1
def ours(std, m, seen=()):
    """functions: name -> parameters; classes: name -> methods, properties, fields; values: names"""
    r = dict(functions={}, classes={}, values=set(), here=set(), types={}); p = file_of(std, m)
    if p is None or m in seen: return r
    lines = open(p, encoding="utf-8").read().replace("\r", "").split("\n"); cls, marks, i = None, [], 0
    while i < len(lines):
        l = lines[i]; i += 1
        if not l.strip() or l.lstrip().startswith("#"): continue
        ind = len(l) - len(l.lstrip()); s = l.strip()
        if ind == 0 and not s.startswith("@"): cls = None if not re.match(r"(class|struct|enum|trait)\b", s) else cls
        if s.startswith("@") and ind <= 4: marks.append(s); continue
        x = re.match(r'(?:extern "[^"]*" (?:link "[^"]*" )*)?def (\w+)\s*(\[[^\]]*\])?\(', s)
        if x and (ind == 0 or ind == 4 and cls):
            whole = s; a = whole.index("(", x.start(1))
            while closing(whole, a) == len(whole) - 1 and not whole.endswith((")", ":")) and i < len(lines): whole += " " + lines[i].strip(); i += 1
            e = closing(whole, a); ps = params(whole[a + 1:e]); f = dict(params=ps, kind="property" if "@property" in marks else "static" if "@staticmethod" in marks else "class" if "@classmethod" in marks else "set" if any(".setter" in k or ".deleter" in k for k in marks) else "")
            if ind == 0: r["functions"][x[1]] = f; r["here"].add(x[1])
            elif f["kind"] != "set":
                if f["kind"] not in ("static",) and ps: f["params"] = ps[1:]
                r["classes"][cls]["methods"].setdefault(x[1], f)
            marks = []; continue
        marks = [] if ind <= 4 else marks
        x = re.match(r"(class|struct|enum|trait) (\w+)\s*(\[[^\]]*\])?\s*(?:\((.*?)\))?\s*:", s)
        if x and ind == 0: cls = x[2]; r["here"].add(cls); r["classes"][cls] = dict(kind=x[1], bases=split(x[4] or ""), methods={}, fields={}); continue
        if ind == 0:
            x = re.match(r"from (\S+) import (.*)", s)
            if x:
                o = ours(std, x[1], (*seen, m)); w = x[2].strip("() ")
                while w.endswith("\\") or w.endswith(","): w = w.rstrip("\\") + lines[i].strip(" ()"); i += 1
                for n in split(w.split("#")[0]):
                    a, _, b = n.partition(" as "); a, b = a.strip(), (b or a).strip()
                    for part in ("functions", "classes"):
                        if a == "*": r[part].update({k: v for k, v in o[part].items() if k[0] != "_"})
                        elif a in o[part]: r[part][b] = o[part][a]
                    if x[1].split(".")[-1][0] == "_": r["here"] |= o["here"] if a == "*" else {b}    # a module's own parts
                    if a == "*": r["values"] |= o["values"]
                    elif a in o["values"]: r["values"].add(b)
                continue
            x = re.match(r"(?:type )?([A-Z]\w*) = ((?:list\[|dict\[|tuple\[|fn\(|\().*)$", s)
            if x: r["types"][x[1]] = x[2]
            x = re.match(r"(?:type |const )?(\w+(?:\s*,\s*\w+)*)\s*(?::[^=]*)?=(?!=)", s)
            if x: r["values"] |= {n.strip() for n in x[1].split(",")}
        elif ind == 4 and cls:
            x = re.match(r"(\w+)\s*:\s*([^=]+)(=.*)?$", s) or re.match(r"(\w+)()\s*(=.*)$", s)
            if x and x[1] not in ("pass", "return"): r["classes"][cls]["fields"][x[1]] = x[2].strip()
            elif r["classes"][cls]["kind"] == "enum" and re.match(r"\w+", s): r["classes"][cls]["fields"][re.match(r"\w+", s)[0]] = ""
    r["values"] = {n for n in r["values"] if n[0] != "_"}
    for part in ("functions", "classes"): r[part] = {k: v for k, v in r[part].items() if k[0] != "_"}
    return r

# ------------------------------------------------------------------ values for a type
# by the name of the parameter, where the type alone says too little
BY_NAME = {
    "encoding": ['"utf-8"', '"latin-1"', '"ascii"'], "errors": ['"strict"', '"ignore"', '"replace"'], "mode": ['"r"', '"w"', '"rb"'], "newline": ['""', '"\\n"'], "sep": ['","', '" "'], "delimiter": ['","'],
    "path": ['"data.txt"', '"folder"', '"folder/a.txt"', '"missing/x.TXT"'], "p": ['"folder/a.txt"', '"data.txt"'], "filename": ['"data.txt"', '"folder/a.txt"'], "file": ['"data.txt"'], "pathname": ['"folder/*.txt"', '"*"'], "paths": ['"a"', '"b/c"'],
    "pattern": ['"[a-c]+"', '"(l)(o)?"', '"^h"'], "repl": ['"<\\\\g<0>>"', '"-"'], "flags": ["0", "2", "8"], "digits": ["2", "4"], "ndigits": ["2", "0", "-1"], "base": ["10", "16", "2"], "width": ["20", "9", "30"], "fillchar": ['"*"'], "chars": ['"h "', '"lo"'],
    "format": ['"%Y-%m-%d"', '"%d.%m.%y %H:%M"'], "fmt": ['"<ih"', '"4s"'], "tabsize": ["4"], "indent": ["2"], "url": ['"http://user@host.org:80/a/b;c?q=1&r=%20x#frag"'], "scheme": ['"http"'], "year": ["2024", "1999"], "month": ["2", "12"], "day": ["29", "1"], "theyear": ["2024"], "themonth": ["2", "12"],
    "hour": ["13", "0"], "minute": ["5", "59"], "second": ["7", "0"], "microsecond": ["123456", "0"], "fold": ["0", "1"], "week": ["9", "52"], "maxsplit": ["1", "2"], "start": ["1", "0"], "stop": ["4", "9"], "step": ["2", "-1"], "seed": ["3"], "level": ["6", "1", "9"], "wbits": ["15", "-15", "31"], "maxlen": ["2"],
    "r": ["2", "3"], "k": ["2", "1"], "n": ["3", "2", "5"], "prob": ["0.25"], "p": ["0.3"], "alpha": ["1.5"], "beta": ["2.0"], "timeout": ["0.01"], "seconds": ["0.001"], "secs": ["0.001"], "default": ["7", '"none"'], "initial": ["10"], "tz": ["datetime.timezone.utc"], "tzinfo": ["datetime.timezone.utc", "datetime.timezone(datetime.timedelta(hours=2))"],
    "date_string": ['"2024-02-29"', '"2024-02-29T13:05:07+02:00"', '"20240229"'], "time_string": ['"13:05:07"', '"13:05:07.5+02:00"'], "h": ["0.3"], "l": ["0.4"], "s": ["0.6"], "v": ["0.7"], "g": ["0.2"], "b": ["0.9"], "y": ["0.5"], "i": ["0.1"], "q": ["0.2"], "strict": ["True"], "type": ['"text/plain"'],
}
TEXTS = ['"hello World"', '"a,b,,c"', '"  Two  words\\n"', '"12"', '""', '"Ünï ß"']
POOL = {
    "int": ["3", "10", "1", "0", "-2", "255"], "float": ["0.5", "2.0", "-1.25", "3", 'float("inf")', "1e10", 'float("nan")', "-0.0"], "bool": ["True", "False"], "str": TEXTS, "bytes": ['b"hello World"', 'b"abc"', 'b""', 'b"\\x00\\xff"'], "complex": ["complex(1, 2)"], "None": ["None"],
    "object": ["3", '"a"', "[1, 2]"], "any": ["3", '"a"', "[1, 2]", "2.5"], "callable": ["lambda x: x", "lambda: 5", "lambda x, y: x + y", "len", "str"], "path": ['"data.txt"', '"folder"', '"folder/a.txt"', '"missing.txt"'],
    "textio": ['io.StringIO("one\\ntwo,2\\n")'], "bytesio": ['io.BytesIO(b"one\\ntwo\\n")'], "slice": ["slice(1, 3)", "slice(None, None, -1)"], "decimal": ['decimal.Decimal("1.25")', 'decimal.Decimal("-3")'], "fraction": ["fractions.Fraction(3, 4)"],
}
for k in "i8 i16 i32 u8 u16 u32 u64".split(): POOL[k] = [f"{k}(3)", f"{k}(100)", f"{k}(0)"]
POOL["f32"] = ["f32(0.5)", "f32(2.0)", "f32(-1.25)"]
# parameters without a type in the modules that only we have
OURS = {"color": ['"red"', "(1, 2, 3)", "(1, 2, 3, 40)"], "setcolor": ['"red"'], "unsetcolor": ['"blue"'], "search_color": ['"red"'], "set_color": ['"red"'], "rect": ["(1, 2, 8, 6)"], "area": ["(1, 2, 3, 4)"], "pos": ["(1, 2)"], "offset": ["(1, 2)", "(-3, 4)"], "center": ["(5, 5)"], "dest": ["(1, 1)"], "size": ["(8, 6)", "(20, 10)"], "start_pos": ["(1, 2)"], "end_pos": ["(9, 7)"],
    "points": ["[(1, 1), (9, 2), (5, 8)]"], "factor": ["2", "(1.5, 0.5)"], "threshold": ["(9, 9, 9, 255)"], "radius": ["3"], "other": [], "box": ["(0, 0, 4, 3)"], "alpha": ["128"], "data": ["[1, 2, 3]"], "blit_sequence": ["[(pygame.surface.Surface((3, 3)), (1, 1))]"], "surfaces": ["[pygame.surface.Surface((3, 3))]"], "k": ["(1, 2)"], "file": ['"data.txt"'], "v": ["1.5"], "o": [], "group": ["pygame.sprite.Group(pygame.sprite.Sprite())"]}
INTS = {"int", "SupportsIndex", "ConvertibleToInt", "_IntType", "FileDescriptor", "_PositiveInteger", "_NegativeInteger", "Integral", "SupportsInt", "Incomplete", "_Level"}
FLOATS = {"float", "SupportsFloat", "ConvertibleToFloat", "_SupportsFloatOrIndex", "Real", "_Number", "_NumberT", "SupportsAbs", "SupportsRound", "SupportsTrunc", "_SupportsCeil", "_SupportsFloor", "SupportsSumNoDefaultT", "_AddableT1", "_AddableT2", "SupportsSub", "SupportsAdd"}
TEXTY = {"str", "LiteralString", "AnyStr", "ReadableText"}
BYTES = {"bytes", "bytearray", "memoryview", "ReadableBuffer", "Buffer", "SizedBuffer", "_BytesLike", "WriteableBuffer", "BytesLike", "_AsciiBuffer"}
PATHS = {"StrPath", "StrOrBytesPath", "FileDescriptorOrPath", "BytesPath", "PathLike", "GenericPath", "_Path"}
LISTS = {"list", "List", "Iterable", "Sequence", "Collection", "Iterator", "MutableSequence", "Reversible", "SupportsLenAndGetItem", "SupportsIter", "SupportsNext", "_SupportsNextT_co", "Generator", "SupportsKeysAndGetItem", "Container", "Sized"}
def values(t, name="", env=None, depth=0):
    """texts of expressions for a type of typeshed or of our own sources; env: type variables and classes -> texts"""
    env = env or {}
    if not t: return BY_NAME.get(name, []) + POOL["any"]
    t = t.strip()
    if t.endswith("?"): return values(t[:-1], name, env, depth) + ["None"]
    try: n = ast.parse(t, mode="eval").body
    except SyntaxError: return POOL["any"]
    v = of(n, name, env, depth); fit = BY_NAME.get(name, [])
    first = [x for x in fit if x in v or v and any(kind(x) == kind(y) for y in v[:3])]
    return list(dict.fromkeys(first + v))
def kind(x):
    if x[:1] in "\"'": return "str"
    if x[:2] in ('b"', "b'"): return "bytes"
    if re.fullmatch(r"-?\d+", x): return "int"
    if re.fullmatch(r"-?\d[\d.e+-]*", x): return "float"
    return x.split("(")[0] if "(" in x else x[:1]
def of(n, name, env, depth):
    if isinstance(n, ast.Constant): return ["None"] if n.value is None else values(n.value, name, env, depth) if isinstance(n.value, str) else [repr(n.value)]
    if isinstance(n, ast.BinOp): return list(dict.fromkeys([x for x in of(n.left, name, env, depth) + of(n.right, name, env, depth) if x != "None"])) + (["None"] if "None" in ast.unparse(n) else [])
    if isinstance(n, ast.Attribute): return of(ast.Name(n.attr), name, env, depth)
    if isinstance(n, ast.Tuple): return ["(" + ", ".join((of(x, "", env, depth + 1) or ["3"])[0] for x in n.elts) + ("," if len(n.elts) == 1 else "") + ")"]
    if isinstance(n, ast.Name):
        i = n.id
        if i in env: return env[i]
        if i in POOL and i not in ("int", "float", "str", "bytes"): return POOL[i]
        if i in INTS: return POOL["int"]
        if i in FLOATS: return POOL["float"]
        if i in TEXTY: return POOL["str"]
        if i in BYTES: return POOL["bytes"]
        if i in PATHS: return POOL["path"]
        if i in LISTS: return ["[3, 1, 2]", "[]", '["b", "a", "b"]']
        if i in ("bool", "complex", "None", "object", "slice"): return POOL[i]
        if i in ("Decimal", "_Decimal", "_DecimalNew"): return POOL["decimal"] + (POOL["int"] if i != "Decimal" else [])
        if i in ("Fraction", "Rational", "_ComparableNum"): return POOL["fraction"]
        if i in ("dict", "Mapping", "MutableMapping"): return ['{"a": 1, "b": 2}']
        if i in ("set", "frozenset", "AbstractSet", "Set"): return ["{1, 2, 3}"]
        if i in ("Any", "Unused", "Incomplete"): return POOL["any"]
        if i in ("TextIO", "SupportsWrite", "SupportsRead", "_TextIOLike", "TextIOWrapper", "_Reader", "_Writer", "SupportsReadline", "StringIO"): return POOL["textio"]
        if i in ("BinaryIO", "IO", "_ReadableFileobj", "_WritableFileobj", "SupportsNoArgReadline", "BufferedReader", "_ReadBinaryMode", "BytesIO"): return POOL["bytesio"] + POOL["textio"]
        if i in ("SupportsRichComparison", "SupportsRichComparisonT", "SupportsDunderLT", "SupportsDunderGT", "SupportsLessThanT"): return ["3", "1"]
        if i == "Callable": return POOL["callable"]
        if re.fullmatch(r"_?[A-Z][A-Za-z]?\w*_?(co|contra)?", i) and (len(i) <= 4 or i.endswith(("T", "_co", "_contra")) or i[:2] == "_T"): return ["3", "1", '"a"']
        return []
    if isinstance(n, ast.List): return ["[3]"]
    if isinstance(n, ast.Subscript):
        b = n.value.attr if isinstance(n.value, ast.Attribute) else getattr(n.value, "id", ""); a = n.slice.elts if isinstance(n.slice, ast.Tuple) else [n.slice]
        if b == "Literal": return [ast.unparse(x) for x in a]
        if b == "Optional": return of(a[0], name, env, depth) + ["None"]
        if b == "Union": return [x for y in a for x in of(y, name, env, depth)]
        if b in ("type", "Type"): return [x for x in ("int", "str", "float")]
        if b in ("tuple", "Tuple"):
            if len(a) == 2 and ast.unparse(a[1]) == "...": v = of(a[0], "", env, depth + 1) or ["3"]; return ["(" + ", ".join(v[:2]) + ("," if len(v[:2]) == 1 else "") + ")"]
            return ["(" + ", ".join((of(x, "", env, depth + 1) or ["3"])[0] for x in a) + ("," if len(a) == 1 else "") + ")"]
        if b in ("dict", "Mapping", "MutableMapping", "Dict", "SupportsItems", "SupportsKeysAndGetItem"):
            k, v = (of(a[0], "", env, depth + 1) or ['"a"']), (of(a[-1], "", env, depth + 1) or ["1"]); return ["{" + ", ".join(f"{x}: {v[j % len(v)]}" for j, x in enumerate(k[:2])) + "}", "{" + f"{k[0]}: {v[0]}" + "}"]
        if b in ("set", "frozenset", "AbstractSet", "Set", "FrozenSet"): return ["{" + ", ".join((of(a[0], "", env, depth + 1) or ["1", "2"])[:3]) + "}"]
        if b in LISTS or b in ("Counter", "deque"):
            v = [x for x in (of(a[0], "", env, depth + 1) or ["3", "1", "2"]) if x != "None"]; v = [x for x in v if kind(x) == kind(v[0])][:4] or ["3"]
            return ["[" + ", ".join(v) + "]", "[" + v[0] + "]", "[]"]
        if b == "Callable":
            m = len(a[0].elts) if a and isinstance(a[0], ast.List) else 1; q = ", ".join("xyzuvw"[:m]); r = ast.unparse(a[-1]) if a else ""
            same = {0: ["lambda: 5"], 1: ["lambda x: x", "lambda x: str(x)", "lambda x: x > 1", "lambda x: [x, x]"], 2: ["lambda x, y: x + y", "lambda x, y: y"]}.get(m, [f"lambda {q}: x"])
            return ([f"lambda{' ' + q if m else ''}: None"] if r == "None" else []) + (["lambda x: x > 1", "lambda x: len(x) > 1"] if m == 1 and r in ("bool", "object") else []) + same
        if b in ("PathLike",): return POOL["path"]
        if b in ("IO", "SupportsWrite", "SupportsRead"): return POOL["textio"] if "str" in ast.unparse(n.slice) else POOL["bytesio"] if "bytes" in ast.unparse(n.slice) else POOL["textio"]
        return of(n.value, name, env, depth)
    return POOL["any"]
