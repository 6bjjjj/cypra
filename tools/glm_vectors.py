"""Writes the structs of std/_glm_vec.cyp between the two marks: one text for every size and type of number.

    python tools/glm_vectors.py            (from the root of the project)
"""
import os

TYPES = [("", "f32", (2, 3, 4)), ("d", "float", (2, 3, 4)), ("i", "i32", (2, 3, 4)), ("u", "u32", (2, 3, 4)), ("b", "bool", (2, 3, 4)), ("u8", "u8", (4,))]
NAMES = {f"{p}vec{n}" for p, _, sizes in TYPES for n in sizes}
SWIZZLES = {2: ["yx"], 3: ["xy", "xz", "yz", "zyx"], 4: ["xy", "xz", "zw", "xyz"]}


def struct(p, t, n):
    c, name = "xyzw"[:n], f"{p}vec{n}"
    kind = "bool" if t == "bool" else "float" if t in ("f32", "float") else "int"
    each = lambda f: ", ".join(f.replace("?", k) for k in c)
    own = each("self.?")
    out = [f"struct {name}:"] + [f"    {k}: {t}" for k in c]
    add = lambda *lines: out.extend("    " + x for x in lines)

    add(f"def __init__(self, {each('?=None')}):")
    add(f"    if {c[-1]} is not None: {own} = {each(t + '(?)')}")
    if n == 4: add(f"    elif z is not None: {own} = four_of_three({t}(0), x, y, z)")
    if n > 2: add(f"    elif y is not None: {own} = {'three' if n == 3 else 'four'}_of_two({t}(0), x, y)")
    add(f"    elif x is not None: {own} = {'two three four'.split()[n - 2]}({t}(0), x)")
    add(f"    else: {own} = {', '.join([t + '(0)'] * n)}")
    if n > 2 and t in ("f32", "u8"):
        for a, b in zip("rgba", c): add("@property", f"def {a}(self) -> {t}: return self.{b}")
    for s in SWIZZLES[n]:
        v = f"{p}vec{len(s)}"
        if v in NAMES and kind != "bool": add("@property", f"def {s}(self) -> {v}: return {v}({', '.join('self.' + k for k in s)})")
    add(f"def _new(self, {each('?')}) -> {name}: return {name}({each('?')})")
    if kind != "bool":
        two = lambda op, f: add("@inline", f"def __{op}__(self, o) -> {name}:", "    b = same(self, o)", f"    return {name}({each(f)})")
        two("add", "self.? + b.?")
        two("sub", "self.? - b.?")
        if t == "f32":
            add("@inline", f"def __mul__(self, o) -> {name}:", "    if hasattr(o, \"_left\"): return o._left(self)      # a matrix or a quaternion", "    else:",
                "        b = same(self, o)", f"        return {name}({each('self.? * b.?')})")
        else: two("mul", "self.? * b.?")
        two("truediv", "self.? / b.?" if kind == "float" else "cut(self.?, b.?)")
        for op, f in [("floordiv", "FloorDiv"), ("mod", "Mod")] + ([("pow", "Pow")] if kind == "float" else [("and", "And"), ("or", "Or"), ("xor", "Xor"), ("lshift", "Shl"), ("rshift", "Shr")]):
            add(f"def __{op}__(self, o) -> {name}: return both({f}(), self, same(self, o))")
        for op, s in zip("add sub mul truediv".split(), "+-*/"): add(f"def __r{op}__(self, o) -> {name}: return same(self, o) {s} self")
        if t[0] != "u": add(f"def __neg__(self) -> {name}: return {name}({each('-self.?')})")
        if kind == "int": add(f"def __invert__(self) -> {name}: return {name}({each('~self.?')})")
        add(f"def __pos__(self) -> {name}: return self", f"def __abs__(self) -> {name}: return abs(self)")
    add(f"def __len__(self) -> int: return {n}", f"def __getitem__(self, i: int) -> {t}: return pick(self, i)")
    add(f"def __setitem__(self, i: int, v): {own} = placed(({own}), i, {'v' if kind == 'bool' else 'scalar(self.x, v)'})")
    add("def __iter__(self):", *[f"    yield self.{k}" for k in c])
    add(f"def __repr__(self) -> str: return shown(\"{name}\", self.to_list(), 0)", f"def __str__(self) -> str: return shown(\"{name}\", self.to_list(), 12)")
    add(f"def to_list(self) -> list[{t}]: return [{own}]", f"def to_tuple(self) -> ({', '.join([t] * n)}): return ({own})")
    add("def to_bytes(self) -> bytes: return to_bytes(self.to_list())")
    return "\n".join(out) + "\n"


path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "std", "_glm_vec.cyp")
text = open(path, encoding="utf-8").read()
first, last = "# ---- begin of the vectors\n", "# ---- end of the vectors\n"
a, b = text.index(first) + len(first), text.index(last)
body = "\n".join(struct(p, t, n) for p, t, sizes in TYPES for n in sizes)
open(path, "w", encoding="utf-8", newline="\n").write(text[:a] + body + text[b:])
