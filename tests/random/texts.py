"""Texts: all lengths around 7, 8, 15 and 16 bytes, characters of one to four bytes, slices, searches, splitting, formats, encoding and decoding with errors, bytes."""
from engine import Gen, pick, number
LITS = ["", "a", "b", " ", "ab", "aa", "abc", ", ", "\n", "x\ty", "0", "42", "-13", "3.5", "1e3", "Hello", "aXbXc", "one two", "seven b", "eight by", "nine byte", "fourteen bytes", "fifteen  bytes!", "sixteen  bytes!!",
        "a text that is clearly longer than that", "é", "سلام", "€5", "😀", "naïve café", "a😀b", "日本語テキスト", "éééééééé", "straße", "a\0b", "\0", "  pad  ", "a,b,,c", "k=v;k2=v2", "ÀÉ", "x" * 15 + "é", "é" + "y" * 14, "tab\there", "line one\nline two\r\nthree\n",
        "quote's", 'double"q', "back\\slash", "%d%%", "{}", "UPPER", "MiXeD cAsE", "007", "+5", " 12 ", "abcabcabc"]
def lit(g): return ascii(g.r.choice(LITS)) if g.chance(.92) else ascii("".join(g.r.choice("ab ,é😀سX1") for _ in range(g.r.randrange(24))))
def small(g): return str(g.r.choice([0, 1, 2, 3, 4, 5, 7, 8, 14, 15, 16, 17, 20, 40, -1, -2, -3, -5, -8, -16, -100, 100]))
def cut(g):
    f = lambda: "" if g.chance(.35) else small(g)
    return f"[{f()}:{f()}]" if g.chance(.75) else f"[{f()}:{f()}:{g.r.choice([1, 2, 3, 7, -1, -2, -3])}]"
def spec_text(g): return g.r.choice(["", "*", "é", "0", " "]) .replace("", "", 1) and g.r.choice("*0.é_") + g.r.choice("<>^") + str(g.r.randrange(1, 24)) + g.r.choice(["", ".3", ".0", ".12"]) if g.chance(.5) else g.r.choice(["", "<", ">", "^"]) + str(g.r.randrange(1, 24)) + g.r.choice(["", ".2", "s", ".5s"])
def spec_int(g): return g.r.choice(["", "*<", "0>", "_^", "<", ">", "^", "="]) + g.r.choice(["", "+", " ", "-"]) + g.r.choice(["", "#"]) + g.r.choice(["", "0"]) + g.r.choice(["", "1", "7", "12", "20"]) + g.r.choice(["d", "x", "X", "b", "o", "", "c" if False else "d"])
def spec_comma(g): return g.r.choice(["", "+", ">", "0"]) + g.r.choice(["", "9", "15"]) + g.r.choice([",", "_"]) + g.r.choice(["d", ""])
def spec_float(g): return g.r.choice(["", "*<", ">", "^", "="]) + g.r.choice(["", "+", " "]) + g.r.choice(["", "0"]) + g.r.choice(["", "8", "14"]) + g.r.choice(["", ".0", ".1", ".3", ".10"]) + g.r.choice(["f", "e", "g", "%", "f"])
def fstring(g):
    s = ""
    for _ in range(g.r.randrange(1, 5)):
        k = g.r.randrange(10)
        if k == 0: s += g.r.choice([" text ", "é", "{{", "}}", ", ", "\\n", "", "%", "سلام "])
        elif k <= 2: s += "{" + g.var("str") + g.r.choice(["", "!r", "!s"]) + "}"
        elif k == 3: s += "{" + g.var("str") + ":" + spec_text(g) + "}"
        elif k == 4: s += "{" + g.var("int") + ":" + spec_int(g) + "}"
        elif k == 5: s += "{" + g.var("int") + ":" + spec_comma(g) + "}"
        elif k == 6: s += "{" + g.var("float") + ":" + spec_float(g) + "}"
        elif k == 7: s += "{" + g.var("str") + ":>{" + g.var("int") + " % 20}}"
        elif k == 8: s += "{" + g.r.choice([g.var("int"), g.var("float"), g.var("bool"), g.var("strs")]) + "}"
        else: s += "{" + g.r.choice([f"len({g.var('str')})", f"{g.var('int')} + 1", f"{g.var('str')}.upper()", f"{g.var('str')}[:3]"]) + g.r.choice(["", "=", "!r"]) + "}"
    return 'f"' + s + '"'
def percent(g):
    parts, vals = "", []
    for _ in range(g.r.randrange(1, 4)):
        k = g.r.randrange(6)
        if k == 0: parts += g.r.choice(["%s", "%10s", "%-8s", "%.3s", "%r"]); vals.append(g.var("str"))
        elif k <= 2: parts += g.r.choice(["%d", "%5d", "%-5d", "%05d", "%+d", "%x", "%o", "%X", "%i"]); vals.append(g.var("int"))
        elif k == 3: parts += g.r.choice(["%f", "%.2f", "%8.3f", "%e", "%g", "%-9.1f"]); vals.append(g.var("float"))
        else: parts += g.r.choice(["%%", " and ", "é", ", "])
    return f'"{parts}"' if not vals and "%" not in parts else f'("{parts}" % ({", ".join(vals)}{"," if len(vals) == 1 else ""}))'
RULES = {
    "small0": [small], "cut": [cut], "cut0": [cut], "char0": [lambda g: ascii(g.r.choice("abX é😀,0\n"))], "sep0": [lambda g: ascii(g.r.choice([x for x in LITS if x][:12] + ["é", "😀", "bc", "o"]))],
    "str0": [lit], "int0": [small, number(-1000, 100000)], "bool0": ["True", "False"], "strs0": ["<strs1>"], "strs10": [], "strs1": ["[<str>, <str>]", "[<str>]", "<str>.split()"], "float0": ["0.5", "-2.25", "1234.5678", "0.0", "1e20", "1.5e-7", "100.0", "-0.125"],
    "bytes0": ["<str>.encode()", 'b"abc"', 'b""', 'b"\\x00\\xff\\x80"', "bytes([<int> & 255, 97])"],
    "str": ["(<str> + <str>)", "(<str> * <count0>)", "<str><cut>", "<str><cut>", "<str>.upper()", "<str>.lower()", "<str>.title()", "<str>.capitalize()", "<str>.swapcase()", "<str>.casefold()", "<str>.strip()", "<str>.lstrip()", "<str>.rstrip()", "<str>.strip(<str>)", "<str>.lstrip(<sep0>)", "<str>.rstrip(<sep0>)",
            "<str>.replace(<str>, <str>)", "<str>.replace(<sep0>, <str>, <small0>)", "<str>.removeprefix(<str>)", "<str>.removesuffix(<str>)", "<str>.join(<strs>)", "<str>.ljust(<small0>)", "<str>.rjust(<small0>, <char0>)", "<str>.center(<small0>, <char0>)", "<str>.center(<small0>)", "<str>.zfill(<small0>)",
            "str(<int>)", "str(<float>)", "repr(<str>)", "str(<strs>)", "(<str> if <bool> else <str>)", "min(<str>, <str>)", "max(<str>, <str>)", fstring, fstring, fstring, percent, "chr((<int>) % 1000 + 32)", "<str>.partition(<sep0>)[<third0>]", "<str>.rpartition(<sep0>)[<third0>]",
            '<str>.encode("ascii", "replace").decode()', '<str>.encode("ascii", "ignore").decode()', '<str>.encode("utf-8").decode("utf-8")', '<bytes>.decode("utf-8", "replace")', '<bytes>.decode("utf-8", "ignore")', '<bytes>.decode("latin-1")', "<bytes>.hex()", "<str>.expandtabs(<tabs0>)", '"{}-{}".format(<str>, <int>)', '"{1}{0:>5}".format(<str>, <str>)', '"{a}/{b:03d}".format(a=<str>, b=<int>)',
            "hex(<int>)", "bin(<int>)", "oct(<int>)", '"".join(reversed(<str>))', '"".join(sorted(<str>))', '"".join([c for c in <str> if c != <char0>])', 'format(<str>, "<")', "<str>.translate(str.maketrans(\"abc\", \"xyz\"))"],
    "count0": ["0", "1", "2", "3", "-1"], "third0": ["0", "1", "2"], "tabs0": ["4", "8", "1"],
    "int": ["len(<str>)", "<str>.count(<str>)", "<str>.find(<str>)", "<str>.rfind(<str>)", "<str>.find(<str>, <small0>)", "<str>.find(<str>, <small0>, <small0>)", "<str>.count(<sep0>, <small0>)", "(<int> + <int>)", "(<int> * 3 % 1009)", "len(<strs>)", "len(<bytes>)", "sum([ord(c) for c in <str>])", "sum(<bytes>)", "len(<str>.encode())", "<bytes>.find(97)", "<str>.index(<char0>)", "int(<str>)", 'int(<str>[:14], 16)', "ord(<str>)"],
    "float": ["(<float> + 0.25)", "(<int> / 8)", "float(<str>)", "float(len(<str>))"],
    "bool": ["<str> == <str>", "<str> != <str>", "<str> < <str>", "<str> <= <str>", "<str> in <str>", "<str> not in <str>", "<str>.startswith(<str>)", "<str>.endswith(<str>)", "<str>.startswith((<str>, <str>))", "<str>.isdigit()", "<str>.isalpha()", "<str>.isalnum()", "<str>.isspace()", "<str>.isupper()", "<str>.islower()",
             "<str>.isidentifier()", "<str>.isascii()", "<str> in <strs>", "not <str>", "(<bool> and <bool>)", "(<bool> or <bool>)", "<bytes> == <bytes>", "<bytes> < <bytes>", "<strs> == <strs>", "<strs> < <strs>", "<str>.startswith(<sep0>, <small0>)", "<str>.istitle()", "<str>.isdecimal()", "<str>.isnumeric()"],
    "strs": ["<str>.split()", "<str>.split(<sep0>)", "<str>.split(<sep0>, <small0>)", "<str>.rsplit(<sep0>, <small0>)", "<str>.rsplit(<sep0>)", "<str>.splitlines()", "<str>.splitlines(True)", "sorted(<strs>)", "list(<str>)", "<strs><cut>", "[c.upper() for c in <str>]", "list(<str>.partition(<sep0>))", "(<strs> + <strs>)", "[x for x in <strs> if x]", "[<str>, <str>, <str>]", "sorted(<strs>, key=len)", "sorted(<strs>, reverse=True)", "[x.strip() for x in <str>.split(<sep0>)]", "[str(x) for x in <bytes>]"],
    "bytes": ["<str>.encode()", '<str>.encode("utf-16-le")' if False else "<str>.encode()", "<bytes><cut>", "(<bytes> + <bytes>)", "bytes([x ^ 32 for x in <bytes>])", "<bytes>.replace(b\"a\", b\"zz\")", "<bytes>.upper()", "bytes(reversed(<bytes>))", "(<bytes> * 2)", "bytes.fromhex(<bytes>.hex())"],
}
def program(seed):
    g = Gen(seed, RULES)
    for c in range(8):
        g.safe = c % 2 == 1; g.w(f"def case{c}(a: str, n: int, words: list[str]):"); g.ind = 1; g.v = {"str": ["a", "b", "s"], "int": ["n", "k"], "strs": ["words", "xs"], "float": ["x"], "bool": ["ok"], "bytes": ["raw"]}
        g.w(f'b, s, k, x, ok, raw = {lit(g)}, {lit(g)}, 3, 2.5, True, a.encode()'); g.w("xs = [a, b]"); depth = [1]
        def block(d):
            for _ in range(g.r.randrange(2, 6)): stmt(d)
        start = len(g.out)
        def stmt(d):
            if len(g.out) - start > 70: d = 9
            k = g.r.randrange(20); v = g.r.choice(["a", "b", "s"])
            if k <= 5: g.do(f"{v} = ({g.e('str', 3)})[:{g.r.choice([20, 40, 90])}]"); g.note(f"repr({v})", f"len({v})")
            elif k == 6: g.do(f"{v} += {g.e('str', 2)}"); g.w(f"{v} = {v}[-{g.r.choice([15, 16, 40])}:]"); g.note(f"repr({v})")
            elif k <= 8: g.do(f"k = ({g.e('int', 3)}) % 100003"); g.note("k")
            elif k == 9: g.do(f"xs = ({g.e('strs', 3)})[:12]"); g.note("xs")
            elif k == 10: g.do(f"raw = ({g.e('bytes', 3)})[:30]"); g.note("raw", "len(raw)")
            elif k == 11: g.do(f"x = {g.e('float', 2)}"); g.w("if abs(x) > 1e30: x = 1.0"); g.note("x")
            elif k == 12: g.do(f"ok = {g.e('bool', 3)}"); g.note("ok")
            elif k == 13 and d < 3: g.w(f"if {g.e('bool', 2)}:"); g.ind += 1; block(d + 1); g.ind -= 1
            elif k == 14 and d < 3:
                c1 = g.new("c"); g.w(f"for {c1} in ({g.e('str', 2)})[:9]:"); g.ind += 1; g.v["str"].append(c1); block(d + 1); g.v["str"].remove(c1); g.ind -= 1
            elif k == 15 and d < 3:
                i, c1 = g.new("i"), g.new("w"); g.w(f"for {i}, {c1} in enumerate(({g.e('strs', 2)})[:5]):"); g.ind += 1; g.v["str"].append(c1); g.v["int"].append(i); block(d + 1); g.v["str"].remove(c1); g.v["int"].remove(i); g.ind -= 1
            elif k == 16 and d < 3: g.w("try:"); g.ind += 1; block(d + 1); g.ind -= 1; g.w("except (ValueError, IndexError, TypeError) as e:"); g.ind += 1; g.note("type(e).__name__"); g.ind -= 1
            elif g.safe: g.do(f'print("#{c}.{len(g.out)}", {g.e("str", 3)})'); g.do(f'print("#{c}.{len(g.out)}", {g.r.choice([g.e("bool", 3), g.e("int", 3), g.e("strs", 3), g.e("float", 2)])})')
            else: g.note(g.e("str", 3)); g.note(g.r.choice([g.e("bool", 3), g.e("int", 3), g.e("strs", 3), g.e("float", 2)]))
        block(1); g.ind = 0
        for args in (f'{lit(g)}, {g.r.randrange(-5, 300)}, ["é", "two words", {lit(g)}]', f'{lit(g)}, {g.r.randrange(5)}, []'):
            g.w("try: " + f"case{c}({args})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__)')
    return g.text()
