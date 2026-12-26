"""Writes input.src, the source text that lexer tokenises (deterministic: the same bytes on every run).

usage: python gen.py [functions]      (default 45000 functions, about 21 MB)

The language: identifiers [A-Za-z_][A-Za-z0-9_]*, some of them keywords; integers (decimal, or hex with 0x); floats
(digits '.' digits); strings in double quotes with backslash escapes; operators of one or two characters; comments from
'#' to the end of the line. The text is ASCII."""
import os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
rng = random.Random(4242)

KEYWORDS = ["fn", "let", "if", "else", "while", "for", "in", "return", "true", "false", "null", "and", "or", "not",
            "break", "continue", "struct"]
NAMES = ("total count index value item items result buffer node left right parent child key keys data size width height "
         "price rate limit offset start end line column token tokens source target score scores user users name names "
         "x y z i j k n m a b c tmp acc sum avg min_value max_value is_ready has_more next_node prev_node").split()
BINOPS = ["+", "-", "*", "/", "%", "==", "!=", "<", ">", "<=", ">=", "&&", "||", "&", "|", "^", "and", "or"]
ASSIGN = ["=", "+=", "-=", "*=", "/="]
WORDS = "alpha beta gamma delta error warning ok done failed retry value of the and to for # ; { } ( ) + - == 42 3.14".split()


def ident():
    r = rng.random()
    if r < 0.8:
        return rng.choice(NAMES)
    if r < 0.95:
        return rng.choice(NAMES) + "_" + str(rng.randint(0, 99))
    return "_" + rng.choice(NAMES).upper()


def string_literal():
    parts = []
    for _ in range(rng.randint(0, 6)):
        r = rng.random()
        if r < 0.1:
            parts.append(rng.choice(["\\n", "\\t", '\\"', "\\\\"]))
        else:
            parts.append(rng.choice(WORDS))
    return '"' + " ".join(parts) + '"'


def atom():
    r = rng.random()
    if r < 0.45:
        return ident()
    if r < 0.65:
        return str(rng.randint(0, 99999))
    if r < 0.68:
        return hex(rng.randint(0, 0xFFFFF))
    if r < 0.8:
        return f"{rng.randint(0, 9999)}.{rng.randint(0, 999):03d}"
    if r < 0.92:
        return string_literal()
    return rng.choice(["true", "false", "null"])


def expr(depth=0):
    r = rng.random()
    if depth > 3 or r < 0.35:
        return atom()
    if r < 0.65:
        return f"{expr(depth + 1)} {rng.choice(BINOPS)} {expr(depth + 1)}"
    if r < 0.72:
        return f"({expr(depth + 1)})"
    if r < 0.82:
        args = ", ".join(expr(depth + 1) for _ in range(rng.randint(0, 3)))
        return f"{ident()}({args})"
    if r < 0.9:
        return f"{ident()}[{expr(depth + 1)}]"
    if r < 0.95:
        return f"not {expr(depth + 1)}"
    return f"{ident()}.{ident()}::{ident()}"


def block(depth, indent, out):
    for _ in range(rng.randint(1, 5 if depth < 2 else 3)):
        statement(depth, indent, out)


def statement(depth, indent, out):
    pad = "    " * indent
    r = rng.random()
    if r < 0.08:
        out.append(f"{pad}# {' '.join(rng.choice(WORDS) for _ in range(rng.randint(1, 8)))}")
    elif r < 0.35:
        out.append(f"{pad}let {ident()} = {expr()};")
    elif r < 0.55:
        out.append(f"{pad}{ident()} {rng.choice(ASSIGN)} {expr()};")
    elif r < 0.65 and depth < 3:
        out.append(f"{pad}if {expr()} {{")
        block(depth + 1, indent + 1, out)
        if rng.random() < 0.4:
            out.append(f"{pad}}} else {{")
            block(depth + 1, indent + 1, out)
        out.append(f"{pad}}}")
    elif r < 0.72 and depth < 3:
        out.append(f"{pad}while {expr()} {{")
        block(depth + 1, indent + 1, out)
        if rng.random() < 0.3:
            out.append(f"{pad}    {rng.choice(['break', 'continue'])};")
        out.append(f"{pad}}}")
    elif r < 0.8 and depth < 3:
        out.append(f"{pad}for {ident()} in {expr()} {{")
        block(depth + 1, indent + 1, out)
        out.append(f"{pad}}}")
    elif r < 0.9:
        out.append(f"{pad}{ident()}({', '.join(expr() for _ in range(rng.randint(0, 3)))});  # call")
    else:
        out.append(f"{pad}return {expr()};")


def function(out):
    params = ", ".join(ident() for _ in range(rng.randint(0, 4)))
    if rng.random() < 0.1:
        out.append(f"struct {ident().title()} {{ {ident()}: {ident()}, {ident()}: {ident()} }}")
    out.append(f"# function {ident()}")
    out.append(f"fn {ident()}({params}) -> {ident()} {{")
    block(0, 1, out)
    out.append("}")
    out.append("")


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 45000
    out = []
    for _ in range(n):
        function(out)
    text = "\n".join(out) + "\n"
    with open(os.path.join(HERE, "input.src"), "w", encoding="ascii", newline="\n") as f:
        f.write(text)
    print(f"input.src: {len(text)} bytes, {text.count(chr(10))} lines, {n} functions")


if __name__ == "__main__":
    main()
