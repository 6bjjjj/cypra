import random, re

def problem(pattern: str) -> str:
    try: re.compile(pattern)
    except re.error as e: return str(e)
    return ""
def first(pattern: str, s: str, flags: int = 0) -> str?:
    m = re.search(pattern, s, flags)
    return m.group() if m is not None else None

test "search, match and fullmatch":
    m = re.search(r"(\w+)@(\w+)\.com", "mail bob@site.com now")!
    assert m.group() == "bob@site.com" and m.group(1) == "bob" and m[2] == "site" and m.groups() == ["bob", "site"]
    assert m.span() == (5, 17) and m.start(2) == 9 and m.end(2) == 13 and m.lastindex == 2
    assert re.match("b", "ab") is None and re.match("a", "ab") is not None
    assert re.fullmatch("a|ab", "ab")!.group() == "ab" and re.fullmatch("a", "ab") is None
    p = re.compile("b+")
    assert p.search("abbb", 2)!.span() == (2, 4) and p.search("abbb", 0, 3)!.span() == (1, 3) and p.match("abbb", 1)!.span() == (1, 4)
    assert p.search("abbb", 99) is None and re.compile("").match("abc", 99)!.start() == 3
    assert repr(m) == "<re.Match object; span=(5, 17), match='bob@site.com'>" and repr(p) == "re.compile('b+')"

test "sets, classes and escapes":
    assert re.findall(r"[a-c]+", "abcd cab xyz") == ["abc", "cab"] and re.findall(r"[^a-c ]+", "abcd cab xyz") == ["d", "xyz"]
    assert re.findall(r"\d+", "a1 22 b333") == ["1", "22", "333"] and re.findall(r"\D+", "a1 b2") == ["a", " b"]
    assert re.findall(r"\w+", "héllo wörld_1 漢字-٣") == ["héllo", "wörld_1", "漢字", "٣"] and re.findall(r"\w+", "héllo", re.ASCII) == ["h", "llo"]
    assert re.findall(r"\S+", " a\tb\u3000c ") == ["a", "b", "c"] and re.findall(r"[\s,]+", "a, b,c") == [", ", ","]
    assert re.findall(r"[]a]+|[a\-z]+|[\]x-]+", "]a a-z x-]") == ["]a", "a", "-z", "x-]"] and re.findall("[é-ü漢]", "aéíü漢字") == ["é", "í", "ü", "漢"]
    assert re.findall(r"\x41\u00e9\101\t\.", "AéA\t.") == ["AéA\t."] and re.findall(r"a.c", "abc a\nc") == ["abc"]

test "anchors":
    assert re.findall(r"^\w+", "ab cd\nef") == ["ab"] and re.findall(r"^\w+", "ab cd\nef", re.M) == ["ab", "ef"]
    assert re.findall(r"\w+$", "ab\ncd\n") == ["cd"] and re.findall(r"\w+$", "ab\ncd\n", re.M) == ["ab", "cd"]
    assert first(r"\w+\Z", "ab\n") is None and first(r"\Aab", "ab") == "ab"
    assert re.findall(r"\bfoo\b", "foo food (foo)") == ["foo", "foo"] and re.findall(r"\Bo", "foo o") == ["o", "o"]

test "quantifiers":
    assert first("a{2,3}", "aaaa") == "aaa" and first("a{2,3}?", "aaaa") == "aa" and first("a{2}", "aaaa") == "aa" and first("a{,2}", "aaaa") == "aa"
    assert first("a{2,}", "aaaa") == "aaaa" and first("a{x}", "a{x}") == "a{x}" and first("x{,}", "xx") == "xx"
    assert first("<.*>", "<a><b>") == "<a><b>" and first("<.*?>", "<a><b>") == "<a>" and first("<.+?>", "<><b>") == "<><b>"
    assert first("(?:ab)+", "ababa") == "abab" and first("(?:ab)+?", "ababa") == "ab" and first("(?:ab){1,2}c", "abababc") == "ababc"
    assert first("a*+a", "aaa") is None and first("(?>a+)b", "aab") == "aab" and first("(?>a|ab)c", "abc") is None
    assert re.match("(a*)*", "b")!.group(1) == "" and re.match("(a|b)*", "abab")!.group(1) == "b" and re.match("(?:(a)|b)*", "ab")!.group(1) == "a"
    assert re.match("(a*)+", "aa")!.span(1) == (2, 2)

test "groups":
    m = re.match(r"(?P<year>\d+)-(?P<month>\d+)(-(\d+))?", "2024-12")!
    assert m.group("year") == "2024" and m["month"] == "12" and m.start("month") == 5
    assert m.groupdict() == {"year": "2024", "month": "12"} and m.groups() == ["2024", "12", "", ""] and m.groups("-") == ["2024", "12", "-", "-"]
    assert m.get(3) is None and m.get(2) == "12" and m.span(3) == (-1, -1) and m.group(4) == "" and m.lastgroup == "month"
    assert m.re.groups == 4 and m.re.groupindex == {"year": 1, "month": 2} and m.expand(r"\2/\g<year>\\") == "12/2024\\"
    n = 0
    try: m.group(5)
    except IndexError: n += 1
    try: m.group("day")
    except IndexError as e:
        assert str(e) == "no such group: 'day'"
        n += 1
    assert n == 2

test "back-references, lookaround and conditions":
    assert first(r"(\w)\1", "hello") == "ll" and first(r"(?P<q>['\"]).*?(?P=q)", "x 'a\"b' y") == "'a\"b'" and first(r"(a)\1", "aA", re.I) == "aA"
    assert re.findall(r"\w+(?=,)", "a, bc, d") == ["a", "bc"] and re.findall(r"\b(?!b)\w+", "a bc d") == ["a", "d"]
    assert re.findall(r"(?<=\$)\d+", "$5 6 $78") == ["5", "78"] and re.findall(r"(?<!\$)\b\d+", "$5 6 $78") == ["6"]
    assert re.match(r"(?=(\w+))a", "abc")!.group(1) == "abc"
    assert first(r"(<)?a(?(1)>|b)", "<a>") == "<a>" and first(r"(<)?a(?(1)>|b)", "ab") == "ab" and first(r"^(<)?a(?(1)>|b)$", "<ab") is None

test "flags":
    assert re.findall("straße|k", "STRAßE Straße K \u212a", re.I) == ["STRAßE", "Straße", "K", "\u212a"] and re.findall("[a-c]+", "aBC", re.IGNORECASE) == ["aBC"]
    assert re.findall("é+", "éÉ", re.I) == ["éÉ"] and re.findall("a.b", "a\nb", re.S) == ["a\nb"] and re.findall("(?s)a.b", "a\nb") == ["a\nb"]
    assert re.findall("(?i:a)b", "Ab AB") == ["Ab"] and re.findall("(?i)a(?-i:b)", "Ab AB") == ["Ab"]
    assert re.compile(r"""
        (\d+)   # digits
        \s* [#] """, re.X).match("12 #")!.group(1) == "12"
    assert re.compile("a", re.I | re.M).flags == 10 and re.findall("^b", "a\nB", re.I | re.M) == ["B"]

test "finditer and findall":
    assert [m.span() for m in re.finditer("a*", "baac")] == [(0, 0), (1, 3), (3, 3), (4, 4)]
    assert re.findall("a|", "ba") == ["", "a", ""] and re.findall("", "ab") == ["", "", ""]
    assert re.findall(r"(\w)=", "a=1 b=2") == ["a", "b"] and re.findall_groups(r"(\w)=(\d)", "a=1 b=2") == [["a", "1"], ["b", "2"]]
    kinds: list[str] = []
    for m in re.finditer(r"(?P<num>\d+)|(?P<name>\w+)|(?P<op>[^\s])", "x1 = 42"): kinds.append(f"{m.lastgroup ?? "?"}:{m.group()}")
    assert kinds == ["name:x1", "op:=", "num:42"]
    n = 0
    try: re.findall(r"(\w)=(\d)", "a=1")
    except ValueError: n += 1
    assert n == 1

test "sub":
    assert re.sub(r"\s+", " ", "a  b \n c") == "a b c" and re.sub("x", "y", "abc") == "abc" and re.sub("a", "b", "aaa", count=2) == "bba"
    assert re.sub(r"(\w+) (\w+)", r"\2 \1", "hello world") == "world hello" and re.sub(r"(?P<x>\d)", r"<\g<x>\g<0>\g<1>>", "7") == "<777>"
    assert re.sub("x*", "-", "abxd") == "-a-b--d-" and re.sub("b", r"\\\n\t", "abc") == "a\\\n\tc" and re.sub("(a)|b", r"[\1]", "ab") == "[a][]"
    assert re.sub(r"\d+", lambda m: str(int(m.group()) * 2), "a1 b22") == "a2 b44" and re.subn("[aeiou]", "", "education") == ("dctn", 5)
    assert re.sub("é", "e", "né café 漢") == "ne cafe 漢" and re.sub("", "-", "漢é") == "-漢-é-"
    messages: list[str] = []
    for r in [r"\2", r"\g<9>", r"\g<x", r"\q"]:
        try: re.sub("(a)", r, "a")
        except re.error as e: messages.append(str(e))
    assert messages == ["invalid group reference 2 at position 1", "invalid group reference 9 at position 3", "missing >, unterminated name at position 3", r"bad escape \q at position 0"]

test "split and escape":
    assert re.split(r"[,;]\s*", "a, b;c") == ["a", "b", "c"] and re.split("x", "abc") == ["abc"] and re.split(",", "a,b,c", maxsplit=1) == ["a", "b,c"]
    assert re.split(r"(-)|(\+)", "1-2+3") == ["1", "-", "", "2", "", "+", "3"] and re.split(r"\b", "a b") == ["", "a", " ", "b", ""] and re.split("", "ab") == ["", "a", "b", ""]
    text = "a.b*c[d]\\ (1+1)=2 é#~\n"
    assert re.fullmatch(re.escape(text), text) is not None and re.escape("a.b c") == r"a\.b\ c"

test "errors":
    assert problem("a(b") == "missing ), unterminated subpattern at position 1" and problem("a)") == "unbalanced parenthesis at position 1"
    assert problem("*a") == "nothing to repeat at position 0" and problem("a**") == "multiple repeat at position 2" and problem("[a") == "unterminated character set at position 0"
    assert problem("[b-a]") == "bad character range b-a at position 1" and problem("a{3,2}") == "min repeat greater than max repeat at position 2"
    assert problem(r"\1") == "invalid group reference 1 at position 1" and problem(r"(a\1)") == "cannot refer to an open group at position 2"
    assert problem("(?P<a>x)(?P<a>y)") == "redefinition of group name 'a' as group 2; was group 1 at position 12" and problem("(?P=b)") == "unknown group name 'b' at position 4"
    assert problem("\\") == "bad escape (end of pattern) at position 0" and problem(r"\q") == r"bad escape \q at position 0" and problem("(?<=a+)b") == "look-behind requires fixed-width pattern"
    assert problem("a\nb(") == "missing ), unterminated subpattern at position 3 (line 2, column 2)"
    try: re.compile("ab[")
    except re.error as e: assert e.pos == 2 and e.msg == "unterminated character set" and e.pattern == "ab["

test "no exponential time, no deep recursion":
    a = "a" * 20000
    assert first("(a*)*b", a) is None and first("^(a|aa)+$", a + "b") is None and first("(a+a+)+b", a) is None and first("(?:a|b)*?c", a) is None
    assert first("(?:(?=(?:a|aa)*c)a)+", a[:300]) is None and first("(x*y*)*z", "xy" * 5000) is None and first("a*a*a*a*b", a) is None
    long = "ab" * 300000
    assert re.match("(?:ab|cd)*", long)!.end() == 600000 and re.match("(a|b)*", long)!.group(1) == "b" and re.match("(?:a(?=b)|b)*?$", long)!.end() == 600000
    assert re.search("(a|b)+c", long + "c")!.end() == 600001 and len(re.findall("(?:ab)+?", long)) == 300000

def count_words(text: str) -> int: return len(re.findall(r"\w+", text))
test "in other threads":
    tasks = [spawn count_words("a b " * i) for i in range(4)]
    assert [t.join() for t in tasks] == [0, 2, 4, 6]
    p = re.compile(r"\d")
    found = [0] * 100
    parallel for i in range(100): found[i] = 1 if p.search(f"a{i}") is not None else 0
    assert sum(found) == 100

test "both engines agree":
    # \b, sets, counts, Arabic and emoji; the pattern with a group that is never empty goes the old way for the places of its groups
    text = "ab12 abc-7 سلام ٣ x1y22 😀z ab\nAB ab"
    for p in [r"\w+", r"[a-c]+\d*", r"\bab\b", r"(?i)ab", r"[^\s]+$", r"(?m)^\w+", r"\d{1,2}", r"[ء-ي]+", r"😀.", r"ab|abc", r"abc|ab", r"x*", r"\B", r"(?s)b.a"]:
        c = re.compile(p)
        found = [m.group() for m in c.finditer(text)]
        assert found == c.findall(text) and found == [m.group(1) or "" for m in re.finditer(f"({p})" if not p.startswith("(?") else p[:4] + "(" + p[4:] + ")", text)]
        at = 0
        for m in c.finditer(text):
            assert text[m.start():m.end()] == m.group() and m.start() >= at
            at = m.end()
        assert "".join(c.split(text)) == c.sub("", text)
    assert re.sub(r"\d+", "#", text) == "ab# abc-# سلام # x#y# 😀z ab\nAB ab" and re.sub(r"(\w)(\d)", r"\2\1", "a1 ب2") == "1a 2ب"
test "patterns are remembered, with their flags":
    n = 0
    for i in range(3000):
        n += len(re.findall("a" + str(i % 90), "a1 a22 a89"))
        n += 1 if re.search("B", "b", re.I) is not None else 0
        n += 1 if re.search("B", "b") is not None else 0
    assert n == 3000 + sum([len(re.findall("a" + str(i % 90), "a1 a22 a89")) for i in range(3000)])
    assert re.compile("a+") is not None and re.compile("a+").sub("b", "caat") == "cbt"
    assert re.subn("a", "b", "aaa", count=-1) == ("aaa", 0) and re.split("a", "xaxax", maxsplit=-1) == ["xaxax"] and re.sub("a", "b", "aaa", count=2) == "bba"

test "the fast engine is in use where it can be, and only there":
    for p in ["abc", r"\d+", r"(?i)get|post", r"[a-z]+@[a-z]+\.com", r"^\w+:", r"(a|b)+c", r"x*", r"\bab\b", "سلام.", r"a{2,5}"]: assert len(re.compile(p).fast) > 0, p
    for p in [r"(a)\1", r"a(?=b)", r"(?<!a)b", r"(?>a+)b", r"a++b"]: assert len(re.compile(p).fast) == 0, p

# Each pattern has to learn 60 blocks of characters. What it knows is lost when the collector runs in between; with CY_GC_STRESS=4096 that happens every
# time, and once made it ask for ever.
test "texts with characters of many blocks":
    s = "".join([chr(0x400 + 300 * k) + "a1 " for k in range(60)])
    for i in range(150): assert len(re.findall(rf"\w+|q{i}", s)) == 60 and re.sub(rf"\d|q{i}", "", s, count=5).count("1") == 55

test "groups whose places follow from the match":
    for p in [r"\{\{(.*?)\}\}", r"(\d{4})-(\d\d)", r"(a+)b(c{2})", r"((a)b*)(?:cc)", r"<(\w+)>", r"k=(.*)", r"(?i)(ab)c+"]: assert len(re.compile(p).frame) > 0, p
    for p in [r"(a+)(b+)", r"(a)|b", r"(a)?b", r"(?:(a)b)+", r"a+(b)c+"]: assert len(re.compile(p).frame) == 0, p
    m = re.search(r"((a)b*)(cc)", "xxabbccx")!
    assert m.groups() == ["abb", "a", "cc"] and m.span(1) == (2, 5) and m.span(3) == (5, 7) and m.lastindex == 3 and re.search(r"((a)b*)cc", "abcc")!.lastindex == 1
    assert re.findall(r"\{\{(.*?)\}\}", "سلام {{ اسم }} و {{}} {{x") == [" اسم ", ""] and re.sub(r"(\w+)=(\d)", r"\2=\1", "é=1 ab=2") == "1=é 2=ab"

# What a pattern finds in a text, by all functions
def everything(p: re.Pattern, s: str) -> str:
    found = [f"{m.start()}-{m.end()}{m.groups()}" for m in p.finditer(s)]
    one = [f"{m.start()}-{m.end()}" if m is not None else "-" for m in [p.search(s), p.match(s), p.fullmatch(s)]]
    return f"{found} {one} {p.sub("<>", s)} {p.subn("#", s, 2)} {p.split(s)}"
def piece(r: random.Random, letters: str, depth: int) -> str:
    k = r.randint(0, 9)
    if k < 4 or depth == 0: out = r.choice(letters)
    elif k < 6: out = r.choice([".", r"\w", r"\d", r"\s", r"\W", "[" + r.choice(letters) + "b-d]", "[^" + r.choice(letters) + "]"])
    elif k < 7: return r.choice(["^", "$", r"\b", r"\B"])
    else: out = r.choice(["(", "(?:"]) + "|".join(["".join([piece(r, letters, depth - 1) for _ in range(r.randint(1, 3))]) for _ in range(r.randint(1, 3))]) + ")"
    return out + r.choice(["", "", "", "*", "+", "?", "*?", "+?", "{1,2}"])
test "both engines find the same with random patterns":
    r = random.Random(11)
    fast = 0
    for i in range(1500):
        letters = ["abc", "ab1 ", "aB\n", "سلا a", "é😀b1"][i % 5]
        p = re.compile("".join([piece(r, letters, 2) for _ in range(r.randint(1, 4))]), r.choice([0, 0, re.I, re.M, re.S]))
        s = "".join([r.choice(letters + "ab ") for _ in range(r.choice([0, 1, 5, 14]))])
        new = everything(p, s)
        kept = p.fast
        if len(kept) > 0: fast += 1
        p.fast = []
        old = everything(p, s)
        p.fast = kept
        assert new == old, f"{p.pattern!r} {p.flags} {s!r}: {new} but {old}"
    assert fast > 1000
