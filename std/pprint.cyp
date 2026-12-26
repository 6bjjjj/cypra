# Data printed so that people can read it, like Python's pprint.
#
#     from pprint import pprint, pformat
#     pprint(data);  pprint(data, width=60, indent=2, sort_dicts=False)
#
# Lists, tuples, sets, dicts, json.Value and texts are broken into lines as in Python; objects of classes are printed on one line.

import json as _json, sys as _sys

struct _Style:
    indent: int
    width: int
    depth: int                  # 0: no limit
    compact: bool
    sort: bool
    underscores: bool

def pprint(object, stream=None, indent: int = 1, width: int = 80, depth: int? = None, compact: bool = False, sort_dicts: bool = True, underscore_numbers: bool = False):
    s = pformat(object, indent, width, depth, compact, sort_dicts, underscore_numbers)
    if stream is None: print(s)
    else: stream.write(s + "\n")
def pp(object, stream=None, indent: int = 1, width: int = 80, depth: int? = None, compact: bool = False, sort_dicts: bool = False, underscore_numbers: bool = False): pprint(object, stream, indent, width, depth, compact, sort_dicts, underscore_numbers)
def pformat(object, indent: int = 1, width: int = 80, depth: int? = None, compact: bool = False, sort_dicts: bool = True, underscore_numbers: bool = False) -> str:
    if indent < 0: raise ValueError("indent must be >= 0")
    if depth is not None and depth <= 0: raise ValueError("depth must be > 0")
    if width == 0: raise ValueError("width must be != 0")
    out: list[str] = []
    _write(object, out, 0, 0, 0, _Style(indent, width, depth ?? 0, compact, sort_dicts, underscore_numbers))
    return "".join(out)
def saferepr(object) -> str: return _short(object, 0, _Style(1, 80, 0, False, True, False))
def isreadable(object) -> bool: return True
def isrecursive(object) -> bool: return False
class PrettyPrinter:
    indent: int = 1
    width: int = 80
    depth: int? = None
    stream: _sys.Stdout? = None
    compact: bool = False
    sort_dicts: bool = True
    underscore_numbers: bool = False
    def pformat(self, object) -> str: return pformat(object, self.indent, self.width, self.depth, self.compact, self.sort_dicts, self.underscore_numbers)
    def pprint(self, object): print(self.pformat(object))

# ---------------------------------------------------------------- on one line

def _sorted_items(d, sort: bool):
    # keys that have an order in their order
    xs = [(k, v) for k, v in d.items()]
    if sort: xs.sort(key=lambda p: p[0])
    return xs
def _short(x, level: int, o: _Style) -> str:
    deep = o.depth > 0 and level >= o.depth
    if isinstance(x, _json.Value): return _short_value(x, level, o)
    elif isinstance(x, dict):
        if not x: return "{}"
        if deep: return "{...}"
        return "{" + ", ".join([_short(k, level + 1, o) + ": " + _short(v, level + 1, o) for k, v in _sorted_items(x, o.sort)]) + "}"
    elif isinstance(x, list):
        if not x: return "[]"
        if deep: return "[...]"
        return "[" + ", ".join([_short(v, level + 1, o) for v in x]) + "]"
    elif isinstance(x, set):
        if not x: return "set()"
        if deep: return "{...}"
        return "{" + ", ".join([_short(v, level + 1, o) for v in sorted(x)]) + "}"
    elif isinstance(x, tuple):
        if deep: return "(...)"
        parts = _parts(x, level + 1, o)
        return "(" + ", ".join(parts) + (",)" if len(parts) == 1 else ")")
    elif isinstance(x, int): return f"{x:_}" if o.underscores else str(x)
    else: return repr(x)
def _parts(x, level: int, o: _Style) -> list[str]:
    if isinstance(x, vartuple): return [_short(v, level, o) for v in x]
    elif isinstance(x, ((),)): return []
    else: return [_short(x[0], level, o)] + _parts(x[1:], level, o)
def _short_value(v: _json.Value, level: int, o: _Style) -> str:
    match v:
        case Obj(d): return _short(d, level, o)
        case List(xs): return _short(xs, level, o)
        case Int(n): return _short(n, level, o)
        case _: return repr(v)

# ---------------------------------------------------------------- on several lines

# Writes x from column `indent` on; `allowance` characters have to fit behind it.
def _write(x, out: list[str], indent: int, allowance: int, level: int, o: _Style):
    s = _short(x, level, o)
    if len(s) <= o.width - indent - allowance or o.depth > 0 and level >= o.depth: out.append(s)
    elif isinstance(x, _json.Value): _write_value(x, out, indent, allowance, level, o)
    elif isinstance(x, dict):
        out.append("{" + " " * (o.indent - 1))
        at = indent + o.indent
        items = _sorted_items(x, o.sort)
        for i, (k, v) in enumerate(items):
            if i > 0: out.append(",\n" + " " * at)
            key = _short(k, level + 1, o)
            out.append(key + ": ")
            _write(v, out, at + len(key) + 2, allowance + 1 if i == len(items) - 1 else 1, level + 1, o)
        out.append("}")
    elif isinstance(x, list): _write_list(x, out, "[", "]", indent, allowance, level, o)
    elif isinstance(x, set): _write_list(sorted(x), out, "{", "}", indent, allowance, level, o)
    elif isinstance(x, tuple):
        end = ",)" if len(x) == 1 else ")"
        out.append("(" + " " * (o.indent - 1))
        _write_tuple(x, out, indent + o.indent, allowance + len(end), level, o)
        out.append(end)
    elif isinstance(x, str): _write_text(x, out, indent, allowance, level, o)
    else: out.append(s)
def _write_value(v: _json.Value, out: list[str], indent: int, allowance: int, level: int, o: _Style):
    match v:
        case Obj(d): _write(d, out, indent, allowance, level, o)
        case List(xs): _write(xs, out, indent, allowance, level, o)
        case Str(s): _write(s, out, indent, allowance, level, o)
        case _: out.append(repr(v))
def _write_list(xs, out: list[str], begin: str, end: str, indent: int, allowance: int, level: int, o: _Style):
    out.append(begin + " " * (o.indent - 1))
    at = indent + o.indent
    line = ",\n" + " " * at
    most = o.width - at + 1
    room = most
    between = ""
    for i, v in enumerate(xs):
        last = i == len(xs) - 1
        if last:
            most -= allowance + 1
            room -= allowance + 1
        if o.compact:
            s = _short(v, level + 1, o)
            n = len(s) + 2
            if room < n:
                room = most
                if between: between = line
            if room >= n:
                room -= n
                out.append(between + s)
                between = ", "
                continue
        out.append(between)
        between = line
        _write(v, out, at, allowance + 1 if last else 1, level + 1, o)
    out.append(end)
def _write_tuple(x, out: list[str], at: int, allowance: int, level: int, o: _Style):
    if isinstance(x, vartuple):
        for i, v in enumerate(x):
            if i > 0: out.append(",\n" + " " * at)
            _write(v, out, at, allowance if i == len(x) - 1 else 1, level + 1, o)
    elif isinstance(x, ((),)): return
    else:
        last = len(x) == 1
        _write(x[0], out, at, allowance if last else 1, level + 1, o)
        if not last: out.append(",\n" + " " * at)
        _write_tuple(x[1:], out, at, allowance, level, o)
def _write_text(x: str, out: list[str], indent0: int, allowance0: int, level: int, o: _Style):
    indent, allowance = indent0, allowance0
    if level == 0:
        indent += 1
        allowance += 1
    width = o.width - indent
    chunks: list[str] = []
    lines = x.splitlines(True)
    for i, line in enumerate(lines):
        final = i == len(lines) - 1
        s = repr(line)
        if len(s) <= width - (allowance if final else 0):
            chunks.append(s)
            continue
        words = _words(line)
        cur = ""
        for j, w in enumerate(words):
            if len(repr(cur + w)) > width - (allowance if final and j == len(words) - 1 else 0):
                if cur: chunks.append(repr(cur))
                cur = w
            else: cur += w
        if cur: chunks.append(repr(cur))
    text = ("\n" + " " * indent).join(chunks)
    out.append("(" + text + ")" if level == 0 and len(chunks) > 1 else text)
# "a  b c" as ["a  ", "b ", "c"]
def _words(s: str) -> list[str]:
    out: list[str] = []
    i = 0
    while i < len(s):
        k = i
        while k < len(s) and not s[k].isspace(): k += 1
        while k < len(s) and s[k].isspace(): k += 1
        out.append(s[i:k])
        i = k
    return out
