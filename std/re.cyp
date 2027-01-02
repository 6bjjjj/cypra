# Regular expressions with Python's syntax and Python's choice of match (leftmost, then the first alternative that works).
#
#     import re
#     if m := re.search(r"(\w+)@(\w+)\.com", "mail bob@site.com now"):
#         print(m.group(1), m.start(), m.groups())              # bob 5 ['bob', 'site']
#     word = re.compile(r"[a-z]+", re.I)                        # compile once what a loop uses often
#     print(word.findall("Ab cd"), word.sub(lambda m: m.group().upper(), "ab cd"))
#
# Differences from Python, because every expression has one static type:
#   * group(n) is a str, and "" when the group took no part in the match; get(n) is None then. groups() is a list,
#     findall() a list[str]: the whole matches, or group 1 when the pattern has exactly one group. For patterns with
#     more groups use findall_groups(), a list of lists, or finditer().
# Supported: . [] \d \w \s \b \A \Z ^ $ | () (?:) (?P<n>) (?P=n) \1 * + ? {m,n}, all of them lazy (*?) or possessive (*+),
# (?=) (?!) (?<=) (?<!) (?>) (?(1)a|b) (?#) (?i) (?i:) (?-i:) and the flags below. Matching uses no recursion, and
# patterns without back-references and conditions never take exponential time.
#
# There are two engines. re.h finds matches with a table of states, some characters per nanosecond, for all patterns without
# back-references, look-around, conditions, (?>) and possessive repetitions, and without loops around something that can be empty like (a*)*.
# The matcher in this file tries one way after the other, as Python does. It serves the other patterns, and finds the groups inside of a match
# that the first engine has found. When a search turns out to be expensive, it starts to remember the dead ends.

I = 2
IGNORECASE = 2
M = 8
MULTILINE = 8
S = 16
DOTALL = 16
X = 64
VERBOSE = 64
A = 256
ASCII = 256

# A pattern that is not valid; pos is the index of the problem in it.
class error(Exception):
    msg: str = ""
    pattern: str = ""
    pos: int = 0

def _error(msg: str, pattern: str, pos: int) -> error:
    where = f"{msg} at position {pos}"
    if "\n" in pattern:
        before = pattern[:pos]
        where += f" (line {before.count("\n") + 1}, column {pos - before.rfind("\n")})"
    return error(where, msg=msg, pattern=pattern, pos=pos)

# ---------------------------------------------------------------- characters

_DIGIT = 1      # \d, \D, \s, \S, \w, \W as bits
_NOT_DIGIT = 2
_SPACE = 4
_NOT_SPACE = 8
_WORD = 16
_NOT_WORD = 32

def _is_digit(c: int) -> bool:
    if c < 128: return c >= 48 and c <= 57
    # str.isdigit() is also true for superscripts, circled digits and the like, but only decimal digits count here
    return chr(c).isdigit() and not any(c >= lo and c <= hi for lo, hi in [(0xB2, 0xB9), (0x1369, 0x1371), (0x19DA, 0x19DA), (0x2070, 0x2793),
        (0x10A40, 0x10A43), (0x10E60, 0x10E68), (0x11052, 0x1105A), (0x1F100, 0x1F10A)])
def _is_space(c: int, ascii: bool) -> bool:
    if c < 128: return c == 32 or c >= 9 and c <= 13 or c >= 28 and c <= 31 and not ascii
    return not ascii and chr(c).isspace()
def _is_word(c: int) -> bool:
    if c < 128: return c >= 97 and c <= 122 or c >= 48 and c <= 57 or c >= 65 and c <= 90 or c == 95
    return chr(c).isalnum()

def _lower(c: int) -> int:
    if c < 128: return c + 32 if c >= 65 and c <= 90 else c
    if c == 0x130: return 105
    s = chr(c).lower()
    return ord(s) if len(s) == 1 else c
def _upper(c: int) -> int:
    if c < 128: return c - 32 if c >= 97 and c <= 122 else c
    s = chr(c).upper()
    return ord(s) if len(s) == 1 else c

# Characters that are equal when case is ignored, where this is more than a lower-case letter and its capital
_FAMILIES = ("Ii\u0130\u0131 Kk\u212a Ss\u017f \u00b5\u039c\u03bc \u00c5\u00e5\u212b \u00df\u1e9e \u01c4\u01c5\u01c6 \u01c7\u01c8\u01c9 "
    + "\u01ca\u01cb\u01cc \u01f1\u01f2\u01f3 \u0345\u0399\u03b9\u1fbe \u0390\u1fd3 \u0392\u03b2\u03d0 \u0395\u03b5\u03f5 "
    + "\u0398\u03b8\u03d1\u03f4 \u039a\u03ba\u03f0 \u03a0\u03c0\u03d6 \u03a1\u03c1\u03f1 \u03a3\u03c2\u03c3 "
    + "\u03a6\u03c6\u03d5 \u03a9\u03c9\u2126 \u03b0\u1fe3 \u0412\u0432\u1c80 \u0414\u0434\u1c81 \u041e\u043e\u1c82 "
    + "\u0421\u0441\u1c83 \u0422\u0442\u1c84\u1c85 \u042a\u044a\u1c86 \u0462\u0463\u1c87 \u1c88\ua64a\ua64b "
    + "\u1e60\u1e61\u1e9b \u1f80\u1f88 \u1f81\u1f89 \u1f82\u1f8a \u1f83\u1f8b \u1f84\u1f8c \u1f85\u1f8d \u1f86\u1f8e "
    + "\u1f87\u1f8f \u1f90\u1f98 \u1f91\u1f99 \u1f92\u1f9a \u1f93\u1f9b \u1f94\u1f9c \u1f95\u1f9d \u1f96\u1f9e \u1f97\u1f9f "
    + "\u1fa0\u1fa8 \u1fa1\u1fa9 \u1fa2\u1faa \u1fa3\u1fab \u1fa4\u1fac \u1fa5\u1fad \u1fa6\u1fae \u1fa7\u1faf \u1fb3\u1fbc "
    + "\u1fc3\u1fcc \u1ff3\u1ffc \ufb05\ufb06")

# Every character that equals c when case is ignored
def _variants(c: int, ascii: bool) -> list[int]:
    if ascii: return [c, _lower(c), _upper(c)] if c < 128 else [c]
    k = _FAMILIES.find(chr(c)) if c != 32 else -1
    if k >= 0:
        while k > 0 and ord(_FAMILIES[k - 1]) != 32: k -= 1
        r: list[int] = []
        while k < len(_FAMILIES) and ord(_FAMILIES[k]) != 32:
            r.append(ord(_FAMILIES[k]))
            k += 1
        return r
    low = _lower(c)
    return [c, low, _upper(low)]

class _Set:
    ranges: list[int] = []      # lo, hi, lo, hi, ...
    kinds: int = 0              # _DIGIT and so on
    neg: bool = False
    fold: bool = False
    ascii: bool = False

    def raw(self, c: int) -> bool:
        for k in range(0, len(self.ranges), 2):
            if c >= self.ranges[k] and c <= self.ranges[k + 1]: return True
        if self.kinds == 0: return False
        if self.kinds & 3:
            d = _is_digit(c) and (c < 128 or not self.ascii)
            if self.kinds & (_DIGIT if d else _NOT_DIGIT): return True
        if self.kinds & 12 and self.kinds & (_SPACE if _is_space(c, self.ascii) else _NOT_SPACE): return True
        if self.kinds & 48:
            w = _is_word(c) and (c < 128 or not self.ascii)
            if self.kinds & (_WORD if w else _NOT_WORD): return True
        return False

    def has(self, c: int) -> bool:
        r = self.raw(c)
        if not r and self.fold:
            for v in _variants(c, self.ascii):
                if self.raw(v):
                    r = True
                    break
        return r != self.neg

    # What holds for characters behind ASCII: 0 none is in the set, 1 all are, 2 it depends
    def wide(self) -> int:
        if self.kinds == 0 or self.ascii and self.kinds & 42 == 0:
            if all(self.ranges[k] < 128 for k in range(1, len(self.ranges), 2)) and not self.fold: return 1 if self.neg else 0
        for k in range(0, len(self.ranges), 2):
            if self.ranges[k] <= 128 and self.ranges[k + 1] == 0x10FFFF: return 0 if self.neg else 1
        return 2

# The characters some part of a pattern can start with
struct _First:
    lo: u64 = 0         # ASCII
    hi: u64 = 0
    wide: bool = False  # maybe something behind ASCII
    any: bool = False   # no information; also possible at the end of the text
    def __or__(self, o: _First) -> _First: return _First(self.lo | o.lo, self.hi | o.hi, self.wide or o.wide, self.any or o.any)

# The bits a .. b of a word, which is the part of the ASCII range that starts at `base`
def _bits(a: int, b: int, base: int) -> u64:
    a = max(a - base, 0)
    b = min(b - base, 63)
    return ~u64(0) >> (63 - (b - a)) << a if a <= b else u64(0)

def _first_set(s: _Set) -> _First:
    lo = u64(0)
    hi = u64(0)
    beyond = False
    for k in range(0, len(s.ranges), 2):
        lo |= _bits(s.ranges[k], s.ranges[k + 1], 0)
        hi |= _bits(s.ranges[k], s.ranges[k + 1], 64)
        if s.ranges[k + 1] > 127: beyond = True
    if s.kinds:
        digit = u64(0x3FF000000000000)
        letter = u64(0x7FFFFFE87FFFFFE)
        space = u64(0x100003E00) if s.ascii else u64(0x1F0003E00)
        if s.kinds & _DIGIT: lo |= digit
        if s.kinds & _NOT_DIGIT: lo |= ~digit
        if s.kinds & _SPACE: lo |= space
        if s.kinds & _NOT_SPACE: lo |= ~space
        if s.kinds & _WORD: lo |= digit
        if s.kinds & _NOT_WORD: lo |= ~digit
        if s.kinds & _WORD: hi |= letter
        if s.kinds & _NOT_WORD: hi |= ~letter
        if s.kinds & (_NOT_DIGIT | _NOT_SPACE): hi = ~u64(0)
    if s.fold:
        if beyond:              # a few characters behind ASCII have variants in it
            for c in range(65, 123):
                if s.raw(c) or any(s.raw(v) for v in _variants(c, s.ascii)): hi |= u64(1) << (c - 64)
        hi |= (hi & 0x7FFFFFE) << 32 | (hi & 0x7FFFFFE00000000) >> 32
    return _First(~lo, ~hi, s.wide() != 0, False) if s.neg else _First(lo, hi, s.wide() != 0, False)

# ---------------------------------------------------------------- parsing

enum _Node:
    Char(c: int)
    Set(s: _Set)
    Seq(items: list[_Node])
    Alt(items: list[_Node])
    Rep(lo: int, hi: int, kind: int, item: _Node)       # hi -1: no limit; kind 0 greedy, 1 lazy, 2 possessive
    Group(n: int, item: _Node)
    At(kind: _Op)
    Ref(n: int, fold: bool)
    Look(behind: bool, neg: bool, item: _Node)
    Atomic(item: _Node)
    Cond(n: int, yes: _Node, no: _Node)

class _Parser:
    src: str
    cs: list[int]                   # src as code points
    flags: int
    i: int = 0
    groups: int = 1                 # number of the next group
    names: dict[str, int] = {}
    open: set[int] = set()          # groups that are not closed yet
    widths: dict[int, (int, int)] = {}
    conds: list[(int, int)] = []    # group numbers in conditions, with the position
    behind: int = -1                # in a lookbehind: number of groups before it
    depth: int = 0

    def fail(self, msg: str, back: int = 0) -> error: return _error(msg, self.src, self.i - back)
    def peek(self) -> int: return self.cs[self.i] if self.i < len(self.cs) else -1
    def next(self) -> int:
        c = self.peek()
        if c >= 0: self.i += 1
        return c
    def eat(self, c: str) -> bool:
        if self.peek() != ord(c): return False
        self.i += 1
        return True

    def alternatives(self, top: bool = False) -> _Node:
        self.depth += 1
        if self.depth > 2000: raise self.fail("pattern is nested too deeply")
        outer = self.flags
        items = [self.sequence(top)]
        while self.eat("|"): items.append(self.sequence(False))
        if not top: self.flags = outer
        self.depth -= 1
        if len(items) == 1: return items[0]
        # single characters make one set
        s = _Set(ascii=self.flags & ASCII != 0)
        for x in items:
            match x:
                case Char(c): s.ranges += [c, c]
                case Set(t) if not t.neg and not t.fold and t.ascii == s.ascii:
                    s.ranges += t.ranges
                    s.kinds |= t.kinds
                case _: return _Node.Alt(items)
        return _Node.Set(s)

    def char(self, c: int) -> _Node:
        if self.flags & I:
            v = _variants(c, self.flags & ASCII != 0)
            if any(x != c for x in v): return _Node.Set(_Set([y for x in v for y in [x, x]]))
        return _Node.Char(c)

    def sequence(self, first: bool) -> _Node:
        out: list[_Node] = []
        while True:
            at = self.i
            c = self.next()
            if c < 0: break
            if c == 124 or c == 41:
                self.i -= 1
                break
            if self.flags & X:
                if _is_space(c, True): continue
                if c == 35:
                    while c >= 0 and c != 10: c = self.next()
                    continue
            if c == 92: out.append(self.escape())
            elif c == 91: out.append(_Node.Set(self.char_set(at)))
            elif c == 46: out.append(_Node.Set(_Set([] if self.flags & S else [10, 10], neg=True)))
            elif c == 94: out.append(_Node.At(_Op.LineStart if self.flags & M else _Op.TextStart))
            elif c == 36: out.append(_Node.At(_Op.LineEnd if self.flags & M else _Op.LastLineEnd))
            elif c == 40:
                g = self.group(at, first and not out)
                if g is not None: out.append(g)
            elif c == 42 or c == 43 or c == 63 or c == 123:
                lo = 1 if c == 43 else 0
                hi = 1 if c == 63 else -1
                if c == 123:
                    if self.peek() == 125:
                        out.append(self.char(c))
                        continue
                    a = self.number()
                    b = a
                    if self.eat(","): b = self.number()
                    if not self.eat("}"):
                        self.i = at + 1
                        out.append(self.char(c))
                        continue
                    lo = max(a, 0)
                    hi = b
                    if hi >= 0 and hi < lo: raise self.fail("min repeat greater than max repeat", self.i - at - 1)
                if not out: raise self.fail("nothing to repeat", self.i - at)
                match out[-1]:
                    case At(_): raise self.fail("nothing to repeat", self.i - at)
                    case Rep(_, _, _, _): raise self.fail("multiple repeat", self.i - at)
                    case _: pass
                kind = 1 if self.eat("?") else 2 if self.eat("+") else 0
                out[-1] = _Node.Rep(lo, hi, kind, out[-1])
            else: out.append(self.char(c))
        return out[0] if len(out) == 1 and not _is_rep(out[0]) else _Node.Seq(out)

    # Digits as a number, -1 when there are none
    def number(self) -> int:
        r = -1
        while self.peek() >= 48 and self.peek() <= 57:
            r = max(r, 0) * 10 + self.next() - 48
            if r >= 4294967295: raise OverflowError("the repetition number is too large")
        return r

    def name(self, end: str) -> str:
        start = self.i
        while self.peek() != ord(end):
            if self.next() < 0: raise self.fail("missing group name") if self.i == start else self.fail(f"missing {end}, unterminated name", self.i - start)
        s = self.src[start:self.i]
        self.i += 1
        if not s: raise self.fail("missing group name", 1)
        return s
    def check_name(self, s: str):
        ok = not _is_digit(ord(s[0])) and all(_is_word(ord(c)) for c in s)
        if not ok: raise self.fail(f"bad character in group name {s!r}", len(s) + 1)

    def refer(self, g: int, back: int, fold: bool) -> _Node:
        if g in self.open: raise self.fail("cannot refer to an open group", back)
        self.check_behind(g)
        return _Node.Ref(g, fold)
    def check_behind(self, g: int):
        if self.behind < 0: return
        if g >= self.groups or g in self.open: raise self.fail("cannot refer to an open group")
        if g >= self.behind: raise self.fail("cannot refer to group defined in the same lookbehind subpattern")

    # A group whose "(" is at `start`. None for things that match nothing by themselves.
    def group(self, start: int, first: bool) -> _Node?:
        name = ""
        outer = self.flags
        if self.eat("?"):
            c = self.next()
            if c < 0: raise self.fail("unexpected end of pattern")
            ch = chr(c)
            if ch == "P":
                if self.eat("<"):
                    name = self.name(">")
                    self.check_name(name)
                elif self.eat("="):
                    name = self.name(")")
                    self.check_name(name)
                    g = self.names.get(name)
                    if g is None: raise self.fail(f"unknown group name {name!r}", len(name) + 1)
                    return self.refer(g, len(name) + 1, self.flags & I != 0)
                else:
                    c = self.next()
                    if c < 0: raise self.fail("unexpected end of pattern")
                    raise self.fail("unknown extension ?P" + chr(c), 3)
            elif ch == "#":
                while True:
                    c = self.next()
                    if c < 0: raise self.fail("missing ), unterminated comment", self.i - start)
                    if c == 41: return None
            elif ch in "=!<":
                behind = ch == "<"
                if behind:
                    c = self.next()
                    if c < 0: raise self.fail("unexpected end of pattern")
                    ch = chr(c)
                    if ch not in "=!": raise self.fail("unknown extension ?<" + ch, 3)
                saved = self.behind
                if behind and saved < 0: self.behind = self.groups
                p = self.alternatives()
                self.behind = saved
                self.close(start)
                return _Node.Look(behind, ch == "!", p)
            elif ch == "(": return self.condition(start)
            elif ch == ":" or ch == ">":
                p = self.alternatives()
                self.close(start)
                return _Node.Atomic(p) if ch == ">" else p if not _is_rep(p) else _Node.Seq([p])
            elif ch in "aiLmsux-":
                if self.inline_flags(ch, start, first): return None
                p = self.alternatives()
                self.close(start)
                self.flags = outer
                return _Node.Seq([p])
            else: raise self.fail("unknown extension ?" + ch, 2)
        n = self.groups
        self.groups += 1
        if name:
            if name in self.names: raise self.fail(f"redefinition of group name {name!r} as group {n}; was group {self.names[name]}", len(name) + 1)
            self.names[name] = n
        self.open.add(n)
        p = self.alternatives()
        self.close(start)
        self.open.remove(n)
        self.widths[n] = self.width(p)
        return _Node.Group(n, p)

    def close(self, start: int):
        if not self.eat(")"): raise self.fail("missing ), unterminated subpattern", self.i - start)

    def condition(self, start: int) -> _Node:
        s = self.name(")")
        g = 0
        if all(c in "0123456789" for c in s):
            g = int(s) if len(s) < 10 else 1 << 30
            if g == 0: raise self.fail("bad group number", len(s) + 1)
            if g >= 1 << 30: raise self.fail(f"invalid group reference {s}", len(s) + 1)
            self.conds.append((g, self.i - len(s) - 1))
        else:
            self.check_name(s)
            g = self.names.get(s) ?? 0
            if g == 0: raise self.fail(f"unknown group name {s!r}", len(s) + 1)
        self.check_behind(g)
        yes = self.sequence(False)
        no = _Node.Seq([])
        if self.eat("|"):
            no = self.sequence(False)
            if self.peek() == 124: raise self.fail("conditional backref with more than two branches")
        self.close(start)
        return _Node.Cond(g, yes, no)

    # (?i) at the start of the pattern: returns True. (?i-s: before a group: False, with the flags set.
    def inline_flags(self, ch: str, start: int, first: bool) -> bool:
        add = 0
        drop = 0
        while ch not in ")-:":
            add |= self.flag(ch, "missing -, : or )")
            if ch == "L": raise self.fail("bad inline flags: cannot use 'L' flag with a str pattern")
            if add & ASCII and add & 32: raise self.fail("bad inline flags: flags 'a', 'u' and 'L' are incompatible")
            c = self.next()
            if c < 0: raise self.fail("missing -, : or )")
            ch = chr(c)
        if ch == ")":
            if not first: raise self.fail("global flags not at the start of the expression", self.i - start)
            self.flags |= add
            return True
        if ch == "-":
            c = self.next()
            if c < 0: raise self.fail("missing flag")
            ch = chr(c)
            if ch not in "aiLmsux": raise self.fail("unknown flag" if ch.isalpha() else "missing flag", 1)
            while ch != ":":
                drop |= self.flag(ch, "missing :")
                if ch in "aLu": raise self.fail("bad inline flags: cannot turn off flags 'a', 'u' and 'L'")
                c = self.next()
                if c < 0: raise self.fail("missing :")
                ch = chr(c)
        if add & drop: raise self.fail("bad inline flags: flag turned on and off", 1)
        if add & 32: self.flags &= ~ASCII
        self.flags = (self.flags | add) & ~drop
        return False
    def flag(self, ch: str, missing: str) -> int:
        match ch:
            case "a": return ASCII
            case "i": return I
            case "m": return M
            case "s": return S
            case "x": return X
            case "u": return 32
            case "L": return 4
            case _: raise self.fail("unknown flag" if ch.isalpha() else missing, 1)

    # Behind a backslash
    def escape(self) -> _Node:
        c = self.peek()
        if c < 0: raise self.fail("bad escape (end of pattern)", 1)
        ascii = self.flags & ASCII != 0
        match chr(c):
            case "A": return self.at(_Op.TextStart)
            case "Z": return self.at(_Op.TextEnd)
            case "b": return self.at(_Op.AsciiEdge if ascii else _Op.WordEdge)
            case "B": return self.at(_Op.NotAsciiEdge if ascii else _Op.NotWordEdge)
            case _: pass
        k = _kind(c)
        if k:
            self.i += 1
            return _Node.Set(_Set(kinds=k, ascii=ascii))
        if c >= 49 and c <= 57:         # a group, or three octal digits
            start = self.i - 1
            self.i += 1
            g = c - 48
            d = self.peek()
            if d >= 48 and d <= 57:
                self.i += 1
                g = g * 10 + d - 48
                e = self.peek()
                if c < 56 and d < 56 and e >= 48 and e < 56:
                    self.i += 1
                    return self.char(self.octal(start))
            if g >= self.groups: raise self.fail(f"invalid group reference {g}", self.i - start - 1)
            return self.refer(g, self.i - start, self.flags & I != 0)
        return self.char(self.code())
    def at(self, op: _Op) -> _Node:
        self.i += 1
        return _Node.At(op)
    def octal(self, start: int) -> int:
        s = self.src[start:self.i]
        v = int(s[1:], 8)
        if v > 255: raise self.fail(f"octal escape value {s} outside of range 0-0o377", len(s))
        return v

    # The character meant by the escape whose letter is at i
    def code(self) -> int:
        start = self.i - 1
        c = self.next()
        k = "abfnrtv".find(chr(c))
        if k >= 0: return [7, 8, 12, 10, 13, 9, 11][k]
        if c == 120: return self.hex(start, 2)
        if c == 117: return self.hex(start, 4)
        if c == 85: return self.hex(start, 8)
        if c >= 48 and c < 56:
            while self.i - start < 4 and self.peek() >= 48 and self.peek() < 56: self.i += 1
            return self.octal(start)
        if c < 128 and _is_word(c) and c != 95: raise self.fail(f"bad escape \\{chr(c)}", 2)
        return c
    def hex(self, start: int, n: int) -> int:
        end = self.i + n
        while self.i < end and self.peek() >= 0 and chr(self.peek()) in "0123456789abcdefABCDEF": self.i += 1
        s = self.src[start:self.i]
        if self.i < end: raise self.fail(f"incomplete escape {s}", len(s))
        v = int(s[2:], 16)
        if v > 0x10FFFF: raise self.fail(f"bad escape {s}", len(s))
        return v

    # Behind the "[" at `start`
    def char_set(self, start: int) -> _Set:
        s = _Set(fold=self.flags & I != 0, ascii=self.flags & ASCII != 0)
        s.neg = self.eat("^")
        first = self.i
        while True:
            at = self.i
            c = self.next()
            if c < 0: raise self.fail("unterminated character set", self.i - start)
            if c == 93 and at > first: return s
            k = 0
            if c == 92:
                k = _kind(self.peek())
                c = self.set_escape(k)
            here = self.i
            if self.eat("-"):
                d = self.next()
                if d < 0: raise self.fail("unterminated character set", self.i - start)
                if d != 93:
                    k2 = 0
                    if d == 92:
                        k2 = _kind(self.peek())
                        d = self.set_escape(k2)
                    if k or k2 or d < c: raise self.fail(f"bad character range {self.src[at:self.i]}", self.i - at)
                    s.ranges += [c, d]
                    continue
                self.i = here
                if k: s.kinds |= k
                else: s.ranges += [c, c]
                s.ranges += [45, 45]
                self.i += 2
                return s
            if k: s.kinds |= k
            else: s.ranges += [c, c]
    def set_escape(self, kind: int) -> int:
        if self.peek() < 0: raise self.fail("bad escape (end of pattern)", 1)
        if kind:
            self.i += 1
            return 0
        return self.code()

    # The least and most characters a part can match; most is capped at 1 << 40
    def width(self, p: _Node) -> (int, int):
        many = 1 << 40
        match p:
            case Char(_) | Set(_): return (1, 1)
            case Seq(items):
                lo, hi = 0, 0
                for x in items:
                    a, b = self.width(x)
                    lo = min(lo + a, many)
                    hi = min(hi + b, many)
                return (lo, hi)
            case Alt(items):
                lo, hi = many, 0
                for x in items:
                    a, b = self.width(x)
                    lo = min(lo, a)
                    hi = max(hi, b)
                return (lo, hi)
            case Rep(m, n, _, x):
                a, b = self.width(x)
                lo = many if a > 0 and m > many // a else a * m
                hi = many if b > 0 and (n < 0 or n > many // b) else b * max(n, 0)
                return (lo, hi)
            case Group(n, x): return self.widths.get(n) ?? self.width(x)
            case Atomic(x): return self.width(x)
            case Cond(_, x, y):
                a, b = self.width(x)
                c, d = self.width(y)
                return (min(a, c), max(b, d))
            case Ref(n, _): return self.widths.get(n) ?? (0, many)
            case At(_) | Look(_, _, _): return (0, 0)

def _is_rep(p: _Node) -> bool:
    match p:
        case Rep(_, _, _, _) | At(_): return True
        case _: return False

def _kind(c: int) -> int:
    match c:
        case 100: return _DIGIT
        case 68: return _NOT_DIGIT
        case 115: return _SPACE
        case 83: return _NOT_SPACE
        case 119: return _WORD
        case 87: return _NOT_WORD
        case _: return 0

# ---------------------------------------------------------------- code generation

enum _Op:
    Char            # x: the character
    Set             # x: offset of its table
    Star            # a set as often as possible, at most y times (-1: no limit); f: what can follow; g: 1 when only the longest run can work
    Run             # a set exactly y times
    Split           # try x, then y; f and g: what they can start with
    Jump            # x
    Save            # slot x = position
    Close           # slot x = position, slot 1 = group number y
    Reset           # slot x = -1
    Iter            # go to y when slot x is this position (-1: fail): a loop must not repeat the empty match
    Look            # what follows here, up to a Done, must match (y = 0) or must not (y = 1); go on at x; id: characters to step back
    Atomic          # the same without going back: what matched is not reconsidered
    Cond            # go to y unless group x has matched
    Ref             # the text of group x again; y: ignore case
    Done            # the end of Look and Atomic
    Match
    TextStart
    TextEnd
    LastLineEnd
    LineStart
    LineEnd
    WordEdge
    NotWordEdge
    AsciiEdge
    NotAsciiEdge

struct _Inst:
    op: _Op
    x: int = 0
    y: int = 0
    f: int = -1     # tables of first characters, -1 for no information
    g: int = -1
    id: int = 0     # of the places where the matcher can go back to, from 0
    late: bool = False      # inside of a loop whose body can match nothing: see _Matcher.note()

class _Compiler:
    parser: _Parser
    code: list[_Inst] = []
    tab: list[bool] = []            # 128 entries per table: is this ASCII character in it
    wide: list[int] = []            # per table: _Set.wide()
    sets: list[_Set] = []
    tables: dict[(u64, u64, int), int] = {}
    slots: int = 2                  # 0: unused, 1: lastindex, then start and end of each group (0: the match), then loop positions
    ids: int = 0
    empties: int = 0                # number of loops around this place whose body can match nothing

    def emit(self, op: _Op, x: int = 0, y: int = 0, f: int = -1, g: int = -1, id: int = 0) -> int:
        if len(self.code) >= 2000000: raise error("pattern is too large")
        self.code.append(_Inst(op, x, y, f, g, id, self.empties > 0))
        return len(self.code) - 1
    def new_id(self) -> int:
        self.ids += 1
        return self.ids - 1

    def table(self, f: _First, wide: int, s: _Set) -> int:
        key = (f.lo, f.hi, wide)
        if wide != 2 and key in self.tables: return self.tables[key]
        at = len(self.tab)
        self.tab.extend([False] * 128)
        for c in range(64):
            if f.lo >> c & 1 == 1: self.tab[at + c] = True
            if f.hi >> c & 1 == 1: self.tab[at + c + 64] = True
        self.wide.append(wide)
        self.sets.append(s)
        if wide != 2: self.tables[key] = at
        return at
    def set_table(self, s: _Set) -> int: return self.table(_first_set(s), s.wide(), s)
    def first_table(self, f: _First) -> int: return -1 if f.any else self.table(f, 1 if f.wide else 0, _Set())

    def nullable(self, p: _Node) -> bool: return self.parser.width(p)[0] == 0

    # What p can start with when `next` follows it
    def first(self, p: _Node, next: _First) -> _First:
        match p:
            case Char(c): return _First(u64(1) << c if c < 64 else u64(0), u64(1) << (c - 64) if c >= 64 and c < 128 else u64(0), c > 127, False)
            case Set(s): return _first_set(s)
            case Seq(items):
                for x in reversed(items): next = self.first(x, next)
                return next
            case Alt(items):
                r = _First()
                for x in items: r = r | self.first(x, next)
                return r
            case Rep(lo, hi, _, x):
                if hi == 0: return next
                r = self.first(x, next)
                return r | next if lo == 0 else r
            case Group(_, x): return self.first(x, next)
            case Atomic(x): return self.first(x, next)
            case At(_) | Look(_, _, _): return next
            case Ref(_, _) | Cond(_, _, _): return _First(any=True)

    # A single character or set, which has much faster loops
    def simple(self, p: _Node) -> _Set?:
        match p:
            case Char(c): return _Set([c, c])
            case Set(s): return s
            case Seq(items): return self.simple(items[0]) if len(items) == 1 else None
            case _: return None

    def put(self, p: _Node, next: _First):
        match p:
            case Char(c): self.emit(_Op.Char, c)
            case Set(s): self.emit(_Op.Set, self.set_table(s))
            case Seq(items):
                follow = [next]
                for x in reversed(items[1:]): follow.append(self.first(x, follow[-1]))
                for x in items: self.put(x, follow.pop())
            case Alt(items):
                rest = [_First()]
                for x in reversed(items): rest.append(rest[-1] | self.first(x, next))
                rest.pop()
                ends: list[int] = []
                for k, x in enumerate(items):
                    if k == len(items) - 1:
                        self.put(x, next)
                        break
                    at = self.emit(_Op.Split, 0, 0, self.first_table(self.first(x, next)), self.first_table(rest.pop()), self.new_id())
                    self.code[at].x = at + 1
                    self.put(x, next)
                    ends.append(self.emit(_Op.Jump))
                    self.code[at].y = len(self.code)
                for e in ends: self.code[e].x = len(self.code)
            case Group(n, x):
                self.emit(_Op.Save, 2 * n + 2)
                self.put(x, next)
                self.emit(_Op.Close, 2 * n + 3, n)
            case At(op):
                ascii = op == _Op.AsciiEdge or op == _Op.NotAsciiEdge
                word = ascii or op == _Op.WordEdge or op == _Op.NotWordEdge
                self.emit(op, self.set_table(_Set(kinds=_WORD, ascii=ascii)) if word else 0)
            case Ref(n, fold): self.emit(_Op.Ref, n, 1 if fold else 0)
            case Look(behind, neg, x):
                back = 0
                if behind:
                    lo, hi = self.parser.width(x)
                    if lo != hi: raise error("look-behind requires fixed-width pattern")
                    back = lo
                at = self.emit(_Op.Look, 0, 1 if neg else 0, id=back)
                self.put(x, _First(any=True))
                self.emit(_Op.Done)
                self.code[at].x = len(self.code)
            case Atomic(x): self.atomic(x)
            case Cond(n, yes, no):
                at = self.emit(_Op.Cond, 2 * n + 3)
                self.put(yes, next)
                end = self.emit(_Op.Jump)
                self.code[at].y = len(self.code)
                self.put(no, next)
                self.code[end].x = len(self.code)
            case Rep(lo, hi, kind, x):
                one = self.simple(x)
                if hi == 0: pass
                elif one is not None and kind != 1: self.star(one, lo, hi, kind == 2, next)
                elif kind == 2: self.atomic(_Node.Rep(lo, hi, 0, x))
                else: self.loop(x, lo, hi, kind == 1, next)

    def atomic(self, x: _Node):
        at = self.emit(_Op.Atomic)
        self.put(x, _First(any=True))
        self.emit(_Op.Done)
        self.code[at].x = len(self.code)

    def star(self, s: _Set, lo: int, hi: int, possessive: bool, next: _First):
        t = self.set_table(s)
        if lo == 1: self.emit(_Op.Set, t)
        elif lo > 1: self.emit(_Op.Run, t, lo)
        if hi == lo: return
        f = _first_set(s)
        apart = not next.any and f.lo & next.lo == 0 and f.hi & next.hi == 0 and not (f.wide and next.wide)
        self.emit(_Op.Star, t, hi - lo if hi >= 0 else -1, self.first_table(next), 1 if possessive or apart and hi < 0 else 0, self.new_id())

    def split(self, lazy: bool, body: int, exit: int, f: int, g: int) -> int:
        id = self.new_id()
        if lazy: return self.emit(_Op.Split, exit, body, g, f, id)
        return self.emit(_Op.Split, body, exit, f, g, id)

    # x{lo,hi}. Iterations behind the first `lo` end the loop when the one before them matched nothing.
    def loop(self, x: _Node, lo: int, hi: int, lazy: bool, next: _First):
        empty = self.nullable(x)
        again = self.first(x, next) | next
        f = self.first_table(self.first(x, again))
        g = self.first_table(next)
        slot = self.slots
        if empty: self.slots += 1
        for _ in range(max(lo - 1, 0) if hi < 0 else lo): self.put(x, again)
        if empty:
            self.emit(_Op.Reset, slot)
            self.empties += 1
        exits: list[int] = []       # code[k].y (Iter) or the way out of a Split to fill in
        if hi < 0 and lo > 0:
            # body; then back to the body, or on
            top = len(self.code)
            self.put(x, again)
            if empty and not lazy: exits.append(self.emit(_Op.Iter, slot))
            s = self.split(lazy, 0, 0, f, g)
            exits.append(s)
            if empty:
                if lazy: self.code[s].y = len(self.code)
                else: self.code[s].x = len(self.code)
                if lazy: self.emit(_Op.Iter, slot, -1)
                self.emit(_Op.Save, slot)
                self.emit(_Op.Jump, top)
            elif lazy: self.code[s].y = top
            else: self.code[s].x = top
        else:
            for _ in range(1 if hi < 0 else hi - lo):
                top = len(self.code)
                if empty and not lazy: exits.append(self.emit(_Op.Iter, slot))
                s = self.split(lazy, 0, 0, f, g)
                exits.append(s)
                if lazy: self.code[s].y = s + 1
                else: self.code[s].x = s + 1
                if empty:
                    if lazy: self.emit(_Op.Iter, slot, -1)
                    self.emit(_Op.Save, slot)
                self.put(x, again)
                if hi < 0: self.emit(_Op.Jump, top)
        if empty: self.empties -= 1
        for e in exits:
            if lazy and self.code[e].op == _Op.Split: self.code[e].x = len(self.code)
            else: self.code[e].y = len(self.code)

# ---------------------------------------------------------------- matching

struct _Saved:      # what to do when the current attempt fails
    pc: int         # go on there; or, when negative, set slot -1 - pc to i and look further
    i: int          # position; then i - 1, ... down to lo
    lo: int
    f: int          # skip the positions whose character is not in this table
_FAILED = -1000000000   # as pc: the choice f has no way left to try at the positions lo .. i

struct _Frame:      # a Look or Atomic that is being matched
    pc: int
    i: int          # where it started
    base: int       # the sizes of `stack` and `log` then
    log: int

# The changing part of a search. It has no reference to the Pattern, and _search() is one function, so that the compiler
# can see that nothing else changes: the iterations of a parallel loop may share a pattern.
class _Matcher:
    text: str
    n: int
    slots: list[int]
    ids: int                    # from the pattern
    refs: bool
    stack: list[_Saved] = []
    frames: list[_Frame] = []
    fuel: int = 0               # work left before the matcher starts to remember
    memo: bool = False
    seen: list[u64] = []        # bit (position * ids + id): this choice was made at this position, and did not lead to a match
    low: int = 0                # positions with bits set
    high: int = -1
    log: list[int] = []         # bits set inside of a Look or Atomic, which may succeed and be tried again
    floor: int = -1             # an empty match at this position does not count
    whole: bool = False         # only a match up to `limit` counts
    limit: int = 0              # a match ends here at the latest; what follows counts for $ and \b

    # Is it known that this choice at this position does not lead to a match?
    def known(self, id: int, i: int) -> bool:
        k = i * self.ids + id
        return self.seen[k >> 6] >> (k & 63) & 1 == 1
    # Writes down that a choice fails at the positions lo .. hi. This is done as soon as it is first tried: when it comes
    # up again, that attempt has failed. Only in a loop that can match nothing it may come up during the attempt, at the
    # same position; there it is done when nothing is left to try.
    def note(self, late: bool, id: int, lo: int, hi: int):
        if late:
            self.stack.append(_Saved(_FAILED, hi, lo, id))
            return
        for i in range(lo, hi + 1):
            k = i * self.ids + id
            self.seen[k >> 6] |= u64(1) << (k & 63)
            if self.frames: self.log.append(k)
        if hi > self.high: self.high = hi
        if lo < self.low: self.low = lo

    def remember(self):
        self.fuel = 1 << 62
        if self.refs: return
        self.memo = True
        self.seen = [u64(0)] * (((self.n + 1) * self.ids >> 6) + 1)
        self.low = self.n
        self.high = -1
    def forget(self):
        if self.high >= 0:
            for k in range(self.low * self.ids >> 6, ((self.high + 1) * self.ids >> 6) + 1): self.seen[k] = u64(0)
        self.low = self.n
        self.high = -1

    def reset(self):
        if self.memo: self.forget()
        for k in range(len(self.slots)): self.slots[k] = -1
        self.stack.clear()
        self.frames.clear()
        self.log.clear()

    # Leaves a Look or Atomic that matched: drops the choices made in it. The old values of slots stay on the stack, or
    # are put back when not `keep`.
    def settle(self, keep: bool) -> _Frame:
        q = self.frames.pop()
        stack = self.stack
        if keep:
            top = q.base
            for k in range(q.base, len(stack)):
                if stack[k].pc < 0 and stack[k].pc != _FAILED:
                    stack[top] = stack[k]
                    top += 1
            while len(stack) > top: stack.pop()
        else:
            while len(stack) > q.base:
                s = stack.pop()
                if s.pc < 0 and s.pc != _FAILED: self.slots[-1 - s.pc] = s.i
        while len(self.log) > q.log:    # these choices did lead to a match
            k = self.log.pop()
            self.seen[k >> 6] &= ~(u64(1) << (k & 63))
        return q

# Finds a match that starts at `at`, or with not `once` there or behind it. Slots 2 and 3 are then its start and end.
def _search(re: Pattern, m: _Matcher, at: int, once: bool) -> bool:
    code = re.code
    tab = re.tab
    text = m.text
    slots = m.slots
    stack = m.stack
    n = m.limit
    m.reset()
    while True:
        # the next position where a match can start
        if not once:
            if re.prefix:
                at = text.find(re.prefix, at)
                if at < 0: return False
            elif re.anchored:
                if at > 0: return False
            elif re.first >= 0:
                while at < n:
                    c = ord(text[at])
                    if tab[re.first + c] if c < 128 else re._wide(re.first, c): break
                    at += 1
                if at == n: return False
        if at > n: return False
        pc = 0
        i = at
        base = 0
        while True:
            q = code[pc]
            ok = True
            match q.op:
                case Char:
                    if i < n and ord(text[i]) == q.x:
                        i += 1
                        pc += 1
                    else: ok = False
                case Set:
                    ok = False
                    if i < n:
                        c = ord(text[i])
                        if tab[q.x + c] if c < 128 else re._wide(q.x, c):
                            i += 1
                            pc += 1
                            ok = True
                case Star:
                    lo = i
                    end = n if q.y < 0 or q.y > n - i else i + q.y
                    if m.memo and m.known(q.id, i): ok = False
                    elif m.memo:
                        while i < end:
                            c = ord(text[i])
                            if not (tab[q.x + c] if c < 128 else re._wide(q.x, c)): break
                            if q.y < 0 and m.known(q.id, i + 1):    # then all further positions are done
                                ok = q.g != 1
                                break
                            i += 1
                        m.note(q.late, q.id, lo, i if q.y < 0 else lo)
                    else:
                        while i < end:
                            c = ord(text[i])
                            if not (tab[q.x + c] if c < 128 else re._wide(q.x, c)): break
                            i += 1
                    if ok:
                        m.fuel -= i - lo >> 2
                        if q.f >= 0:
                            while i >= lo:
                                if i < n:
                                    c = ord(text[i])
                                    if tab[q.f + c] if c < 128 else re._wide(q.f, c): break
                                if q.g == 1: i = lo
                                i -= 1
                        pc += 1
                        if i < lo: ok = False
                        elif i > lo and q.g != 1: stack.append(_Saved(pc, i - 1, lo, q.f))
                case Run:
                    end = i + q.y
                    if end > n: ok = False
                    while ok and i < end:
                        c = ord(text[i])
                        if tab[q.x + c] if c < 128 else re._wide(q.x, c): i += 1
                        else: ok = False
                    pc += 1
                case Split:
                    m.fuel -= 1
                    c = ord(text[i]) if i < n else -1
                    a = q.f < 0 or c >= 0 and (tab[q.f + c] if c < 128 else re._wide(q.f, c))
                    b = q.g < 0 or c >= 0 and (tab[q.g + c] if c < 128 else re._wide(q.g, c))
                    if not a and not b or m.memo and m.known(q.id, i): ok = False
                    else:
                        if m.memo: m.note(q.late, q.id, i, i)
                        if a and b: stack.append(_Saved(q.y, i, i, -1))
                        pc = q.x if a else q.y
                case Jump: pc = q.x
                case Save:
                    stack.append(_Saved(-1 - q.x, slots[q.x], 0, 0))
                    slots[q.x] = i
                    pc += 1
                case Close:
                    stack.append(_Saved(-1 - q.x, slots[q.x], 0, 0))
                    stack.append(_Saved(-2, slots[1], 0, 0))
                    slots[q.x] = i
                    slots[1] = q.y
                    pc += 1
                case Reset:
                    stack.append(_Saved(-1 - q.x, slots[q.x], 0, 0))
                    slots[q.x] = -1
                    pc += 1
                case Iter:
                    if slots[q.x] != i: pc += 1
                    elif q.y >= 0: pc = q.y
                    else: ok = False
                case Match:
                    if (m.whole and i != n) or i == m.floor: ok = False
                    else:
                        slots[2] = at
                        slots[3] = i
                        return True
                case Look | Atomic:
                    if q.id > i:        # a look-behind that would start before the text
                        pc = q.x
                        ok = q.y == 1
                    else:
                        base = len(stack)
                        m.frames.append(_Frame(pc, i, base, len(m.log)))
                        i -= q.id
                        pc += 1
                case Done:
                    look = code[m.frames[-1].pc]
                    frame = m.settle(look.y == 0)
                    base = m.frames[-1].base if m.frames else 0
                    if look.op == _Op.Look: i = frame.i
                    pc = look.x
                    ok = look.y == 0
                case Cond: pc = pc + 1 if slots[q.x] >= 0 else q.y
                case Ref:
                    k = slots[2 * q.x + 2]
                    end = slots[2 * q.x + 3]
                    if k < 0 or end < 0 or end - k > n - i: ok = False
                    else:
                        while k < end and ok:
                            c = ord(text[k])
                            d = ord(text[i])
                            if c != d and (q.y == 0 or _lower(c) != _lower(d)): ok = False
                            k += 1
                            i += 1
                        pc += 1
                case _:
                    ok = re._edge(q, text, i, m.n)
                    pc += 1
            if ok: continue
            # back to the last choice
            m.fuel -= 1
            if m.fuel < 0: m.remember()
            while not ok:
                if len(stack) == base:
                    if not m.frames: break
                    # nothing inside of this Look or Atomic matched
                    frame = m.frames.pop()
                    base = m.frames[-1].base if m.frames else 0
                    if not m.frames: m.log.clear()
                    look = code[frame.pc]
                    if look.y == 1:
                        i = frame.i
                        pc = look.x
                        ok = True
                    continue
                s = stack.pop()
                if s.pc < 0:
                    if s.pc == _FAILED: m.note(False, s.f, s.lo, s.i)
                    else: slots[-1 - s.pc] = s.i
                    continue
                i = s.i
                if s.f >= 0:
                    while i >= s.lo:
                        if i < n:
                            c = ord(text[i])
                            if tab[s.f + c] if c < 128 else re._wide(s.f, c): break
                        i -= 1
                    if i < s.lo: continue
                pc = s.pc
                if i > s.lo: stack.append(_Saved(pc, i - 1, s.lo, s.f))
                ok = True
            if not ok: break
        if once: return False
        at += 1

# The next match behind the last one
def _advance(re: Pattern, m: _Matcher) -> bool:
    end = m.slots[3]
    m.floor = end if m.slots[2] == end else -1
    return _search(re, m, end, False)

class Match:
    string: str
    re: Pattern
    spans: list[int]        # start and end of each group, -1 when it took no part
    last: int = -1

    def _index(self, g) -> int:
        if isinstance(g, str):
            k = self.re.groupindex.get(g)
            if k is None: raise IndexError(f"no such group: {g!r}")
            return k
        else:
            if g < 0 or g > self.re.groups: raise IndexError(f"no such group: {g}")
            return g
    # The text of a group, given by number or name; "" when it took no part in the match. Group 0 is the whole match.
    def group(self, g=0) -> str: return self.get(g) ?? ""
    # The same, with None for a group that took no part
    def get(self, g) -> str?:
        k = self._index(g)
        return self.string[self.spans[2 * k]:self.spans[2 * k + 1]] if self.spans[2 * k + 1] >= 0 else None
    def __getitem__(self, g) -> str: return self.group(g)
    def groups(self, default: str = "") -> list[str]: return [self.get(k) ?? default for k in range(1, self.re.groups + 1)]
    def groupdict(self, default: str = "") -> dict[str, str]: return {k: self.get(g) ?? default for k, g in self.re.groupindex.items()}
    def start(self, g=0) -> int: return self.spans[2 * self._index(g)]
    def end(self, g=0) -> int: return self.spans[2 * self._index(g) + 1]
    def span(self, g=0) -> (int, int): return (self.start(g), self.end(g))
    # Number and name of the group that was closed last
    @property
    def lastindex(self) -> int?: return self.last if self.last > 0 else None
    @property
    def lastgroup(self) -> str?:
        for k, g in self.re.groupindex.items():
            if g == self.last: return k
        return None
    # The replacement text of sub() for this match
    def expand(self, template: str) -> str: return _Template(self.re, template).fill(self.string, self.spans, 0)
    def __repr__(self) -> str: return f"<re.Match object; span=({self.start()}, {self.end()}), match={self.group()!r}>"

class Pattern:
    pattern: str
    flags: int
    groups: int                     # number of capturing groups
    groupindex: dict[str, int]      # name -> number
    code: list[_Inst]
    tab: list[bool]
    wide: list[int]
    sets: list[_Set]
    slots: int
    ids: int
    refs: bool                      # has back-references or conditions, so an attempt depends on more than its position
    prefix: str = ""                # every match starts with this
    first: int = -1                 # table of the characters a match can start with
    anchored: bool = False          # matches only at the start of the text
    fast: list[u64] = []            # the pattern for the engine in re.h; empty when it cannot take it
    id: int = 0                     # its number there
    asked: list[_Set] = []          # sets that contain only some of the characters behind ASCII
    frame: list[int] = []           # where the groups begin and end, when start and end of the match say it; see _Borders
    final: int = -1                 # then: the group that ends last

    # Is the character c, which is not ASCII, in the table at x?
    def _wide(self, x: int, c: int) -> bool:
        k = self.wide[x >> 7]
        return k == 1 or k == 2 and self.sets[x >> 7].has(c)
    def _word(self, x: int, c: int) -> bool: return self.tab[x + c] if c < 128 else self._wide(x, c)
    # Does a condition on the position hold?
    def _edge(self, q: _Inst, text: str, i: int, n: int) -> bool:
        match q.op:
            case TextStart: return i == 0
            case TextEnd: return i == n
            case LastLineEnd: return i == n or i == n - 1 and ord(text[i]) == 10
            case LineStart: return i == 0 or ord(text[i - 1]) == 10
            case LineEnd: return i == n or ord(text[i]) == 10
            case _:
                a = i > 0 and self._word(q.x, ord(text[i - 1]))
                b = i < n and self._word(q.x, ord(text[i]))
                return n > 0 and (a != b) == (q.op == _Op.WordEdge or q.op == _Op.AsciiEdge)

    def _matcher(self, s: str, endpos: int) -> _Matcher:
        text = s[:max(endpos, 0)] if endpos < len(s) else s
        n = len(text)
        # room for the slots that a match sets, two entries each: otherwise a short match spends its time on growing the stack
        return _Matcher(text, n, [-1] * self.slots, self.ids, self.refs, [_Saved(0, 0, 0, 0)] * (2 * self.slots), fuel=20000 + 16 * n, limit=n)
    # The match that r has found
    def _found(self, r: _Run) -> Match:
        _places(self, r, self.groups > 0)
        return Match(r.s, self, [r.a, r.b] if self.groups == 0 else r.slots[2:2 * self.groups + 4], r.slots[1] if self.groups > 0 else -1)
    def _at(self, s: str, pos: int, endpos: int, whole: bool) -> Match?:
        r = _Run(s, max(min(pos, len(s)), 0), max(endpos, 0), 1)
        r.mode = 3 if whole else 1
        return self._found(r) if r.start <= r.stop and _next(self, r) else None

    # A match that starts exactly at pos
    def match(self, s: str, pos: int = 0, endpos: int = 9223372036854775807) -> Match?: return self._at(s, pos, endpos, False)
    # A match of everything from pos to endpos
    def fullmatch(self, s: str, pos: int = 0, endpos: int = 9223372036854775807) -> Match?: return self._at(s, pos, endpos, True)
    # The first match anywhere
    def search(self, s: str, pos: int = 0, endpos: int = 9223372036854775807) -> Match?:
        r = _Run(s, max(min(pos, len(s)), 0), max(endpos, 0), 1)
        return self._found(r) if _next(self, r) else None
    # All matches that do not overlap, from left to right
    def finditer(self, s: str, pos: int = 0, endpos: int = 9223372036854775807) -> Iterator[Match]:
        r = _Run(s, max(min(pos, len(s)), 0), max(endpos, 0), 2)
        while _next(self, r): yield self._found(r)
    def findall(self, s: str, pos: int = 0, endpos: int = 9223372036854775807) -> list[str]:
        if self.groups > 1: raise ValueError(f"findall() returns one string per match, but this pattern has {self.groups} groups; use findall_groups() or finditer()")
        out: list[str] = []
        r = _Run(s, max(min(pos, len(s)), 0), max(endpos, 0), 16)
        while _next(self, r): out.append(_whole(r) if self.groups == 0 else _group(self, r, 1))
        return out
    # The groups of every match
    def findall_groups(self, s: str) -> list[list[str]]:
        out: list[list[str]] = []
        r = _Run(s, 0, len(s), 16)
        while _next(self, r): out.append([_group(self, r, g) for g in range(1, self.groups + 1)])
        return out

    # Replaces the first `count` matches (0: all of them). `repl` is a text, in which \1, \g<1> and \g<name> stand for
    # groups, or a function from Match to str.
    def sub(self, repl, s: str, count: int = 0) -> str: return self.subn(repl, s, count)[0]
    # The same with the number of replacements
    def subn(self, repl, s: str, count: int = 0) -> (str, int):
        template = ""
        if isinstance(repl, str): template = repl
        t = _Template(self, template)
        if count < 0: return (s, 0)
        r = _Run(s, 0, len(s), 16)
        if isinstance(repl, str) and self.fast and not t.groups:
            out, done = _replace(self, r, t.texts[0].encode(), count)
            if r.fast: return (out, done)
            r = _Run(s, 0, len(s), 16)
        out = ""
        done = 0
        last = 0                    # the end of the last match, as r counts it
        while _next(self, r):
            if isinstance(repl, str): pass
            elif r.fast and r.ascii and (self.groups == 0 or len(self.frame) > 0):
                # all matches that are known by now in one go
                n = r.n - r.k + 1
                if count > 0: n = min(n, count - done)
                out += self._several(repl, s, r.spans, r.k - 1, n, last)
                r.k += n - 1
                last = _to(r)
                done += n
                if done == count: break
                continue
            at = _from(r)
            if at > last:
                if r.ascii or not r.fast: out += s[last:at]
                else: out += s.encode()[last:at].decode()
            if isinstance(repl, str):
                if t.groups: _places(self, r, True)
                out += t.fill(s, r.slots, 2)
            else: out += repl(self._found(r))
            last = _to(r)
            done += 1
            if done == count: break
        if done == 0: return (s, 0)
        if r.ascii or not r.fast: out += s[last:r.size if r.fast else len(s)]
        else: out += s.encode()[last:r.size].decode()
        return (out, done)
    # The part of the result of subn() for the matches number first to first + n - 1 in `spans`, from the end of the one before on
    def _several(self, repl, s: str, spans: list[int], first: int, n: int, last: int) -> str:
        out = ""
        for k in range(first, first + n):
            a, b = spans[2 * k], spans[2 * k + 1]
            if a > last: out += s[last:a]
            m = [0] * (2 + len(self.frame))
            m[0], m[1] = a, b
            for i, x in enumerate(self.frame): m[i + 2] = a + x if x >= 0 else b + x + 1
            out += repl(Match(s, self, m, self.final))
            last = b
        return out
    # The parts of s between the matches, at most maxsplit cuts (0: no limit); captured groups are put in between.
    def split(self, s: str, maxsplit: int = 0) -> list[str]:
        out: list[str] = []
        last = 0
        r = _Run(s, 0, len(s), 16)
        cuts = 0
        while maxsplit >= 0 and _next(self, r):
            out.append(_cut(r, last, _from(r)))
            for g in range(1, self.groups + 1): out.append(_group(self, r, g))
            last = _to(r)
            cuts += 1
            if cuts == maxsplit: break
        out.append(_cut(r, last, r.size if r.fast else len(s)))
        return out
    def __repr__(self) -> str: return f"re.compile({self.pattern!r})"

# ---------------------------------------------------------------- the other engine

extern "re.h" def cyr_id() -> int threadsafe
extern "re.h" def cyr_matches(prog: list[u64], id: int, text: str, at: int, end: int, mode: int, out: list[int], most: int) -> int threadsafe changes out
extern "re.h" def cyr_pages(prog: list[u64], id: int, text: str, at: int, every: bool, out: list[int]) -> int threadsafe changes out
extern "re.h" def cyr_define(prog: list[u64], id: int, pages: list[int], answers: list[u64]) threadsafe
extern "re.h" def cyr_known(pattern: str, flags: int) -> _Kept? threadsafe
extern "re.h" def cyr_keep(pattern: str, flags: int, kept: _Kept) threadsafe

# Places in a text as bytes and as characters. In UTF-8 the bytes behind the first one of a character begin with the bits 10.

# How many characters begin in the bytes d[a:b]?
def _count(d: bytes, a: int, b: int) -> int:
    n = 0
    for i in range(a, b): n += int(d[i] & 0xC0 != 0x80)
    return n
# The byte where character number i begins
def _byte(s: str, i: int) -> int:
    d = s.encode()
    n = len(d)
    p = 0
    while n - p >= 256 and i >= 256:
        k = _count(d, p, p + 256)
        if k > i: break
        i -= k
        p += 256
    while p < n:
        if d[p] & 0xC0 != 0x80:
            if i == 0: break
            i -= 1
        p += 1
    return p
# The byte that begins `by` characters before (by < 0) or behind byte p
def _move(s: str, p: int, by: int) -> int:
    d = s.encode()
    n = len(d)
    while by < 0 and p > 0:
        p -= 1
        while p > 0 and d[p] & 0xC0 == 0x80: p -= 1
        by += 1
    while by > 0 and p < n:
        p += 1
        while p < n and d[p] & 0xC0 == 0x80: p += 1
        by -= 1
    return p

# Writes a pattern as re.h wants it, once from left to right and once from right to left
class _Lean:
    parser: _Parser
    insts: list[u64] = []
    sets: list[u64] = []
    known: dict[(u64, u64, int), int] = {}
    asked: list[_Set] = []
    uses: int = 0
    word: bool = False              # asks which characters behind ASCII belong to words
    needs: list[u64] = []           # see need()
    back: bool = False
    ok: bool = True

    def here(self) -> int: return len(self.insts) // 3
    def emit(self, op: int, x: int, y: int) -> int:
        if len(self.insts) > 60000: self.ok = False
        else: self.insts += [u64(op), u64(x), u64(y)]
        return self.here() - 1
    def one(self, s: _Set):
        f = _first_set(s)
        wide = s.wide()
        key = (f.lo, f.hi, wide)
        k = self.known.get(key) ?? -1 if wide != 2 else -1
        if k < 0:
            k = len(self.sets) // 3
            if wide == 2:
                self.asked.append(s)
                if len(self.asked) > 60: self.ok = False
            self.sets += [f.lo, f.hi, u64(wide if wide < 2 else len(self.asked) + 1)]
            self.known[key] = k
        self.emit(0, k, self.here() + 1)

    def put(self, p: _Node):
        if not self.ok: return
        match p:
            case Char(c): self.one(_Set([c, c]))
            case Set(s): self.one(s)
            case Seq(items):
                for k in range(len(items)): self.put(items[len(items) - 1 - k if self.back else k])
            case Group(_, x): self.put(x)
            case Alt(items):
                ends: list[int] = []
                for k, x in enumerate(items):
                    if k == len(items) - 1: self.put(x)
                    else:
                        at = self.emit(1, 0, 0)
                        self.put(x)
                        ends.append(self.emit(1, 0, 0))
                        self.ways(at, at + 1, self.here())
                for e in ends: self.ways(e, self.here(), self.here())
            case At(op):
                k = _CONDITIONS.index(op)
                self.uses |= [1, 1, 5, 3, 3, 9, 9, 9, 9][k]
                if k == 5 or k == 6: self.word = True
                self.emit(2, k, self.here() + 1)
            case Rep(lo, hi, kind, x):
                if hi == 0: return
                # a loop around something that can be empty has rules of its own
                if kind == 2 or hi != 1 and self.parser.width(x)[0] == 0: self.ok = False
                for _ in range(lo - 1 if hi < 0 and lo > 0 else lo):
                    self.put(x)
                    if not self.ok: return
                if hi < 0 and lo > 0:
                    top = self.here()
                    self.put(x)
                    at = self.emit(1, 0, 0)
                    if kind == 1: self.ways(at, at + 1, top)
                    else: self.ways(at, top, at + 1)
                    return
                exits: list[int] = []
                for _ in range(1 if hi < 0 else hi - lo):
                    at = self.emit(1, 0, 0)
                    exits.append(at)
                    self.put(x)
                    if hi < 0: self.emit(1, at, at)
                    if not self.ok: return
                for at in exits:
                    if kind == 1: self.ways(at, self.here(), at + 1)
                    else: self.ways(at, at + 1, self.here())
            case _: self.ok = False
    # The ASCII characters that every match contains next to each other: the bits of a set in two numbers, 0 and 0 behind the end of each row
    def need(self, p: _Node):
        match p:
            case Char(c): self.need_one(_first_set(_Set([c, c])))
            case Set(s): self.need_one(_first_set(s))
            case Seq(items):
                for x in items: self.need(x)
            case Group(_, x): self.need(x)
            case At(_): pass
            case Rep(lo, hi, _, x):
                one = False
                match x:
                    case Char(_) | Set(_): one = True
                    case _: pass
                if one and lo == hi and lo <= 4:
                    for _ in range(lo): self.need(x)
                else:
                    if lo > 0: self.need(x)
                    self.need_one(_First())
                    if lo > 0 and one: self.need(x)
            case _: self.need_one(_First())
    def need_one(self, f: _First):
        if len(self.needs) < 128: self.needs += [f.lo, f.hi]        # the first 64 are enough
    def ways(self, at: int, x: int, y: int):
        if self.ok: self.insts[3 * at + 1], self.insts[3 * at + 2] = u64(x), u64(y)

    def program(self, root: _Node) -> list[u64]:
        self.put(root)
        self.emit(3, 0, 0)
        back = self.here()
        self.back = True
        self.put(root)
        self.emit(3, 0, 0)
        if not self.ok: return []
        self.need(root)
        asks = len(self.asked) + int(self.word)
        return [u64(self.here()), 0, u64(back), u64(len(self.sets) // 3), u64(self.uses), u64(asks), u64(len(self.needs) // 2)] + self.insts + self.sets + self.needs
_CONDITIONS = [_Op.TextStart, _Op.TextEnd, _Op.LastLineEnd, _Op.LineStart, _Op.LineEnd, _Op.WordEdge, _Op.NotWordEdge, _Op.AsciiEdge, _Op.NotAsciiEdge]

# Tells re.h about the kinds of characters that occur in the text from byte `at` on
# These lists can make the collector run, which may take the automaton with all that it knows; whoever finds something missing after that asks for
# `every` group of characters of the text, and then nothing is allocated before the search.
def _define(re: Pattern, s: str, at: int, every: bool):
    pages = [0] * cyr_pages(re.fast, re.id, s, at, every, [])
    n = cyr_pages(re.fast, re.id, s, at, every, pages)
    if n != len(pages): return          # the automaton went in between: the next call wants all of them
    answers = [u64(0)] * (256 * n)
    for p, page in enumerate(pages):
        for k in range(256):
            c = page * 256 + k
            if c < 128 or 0xD800 <= c < 0xE000: continue
            for i, x in enumerate(re.asked):
                if x.has(c): answers[256 * p + k] |= u64(1) << i
            if _is_word(c): answers[256 * p + k] |= u64(1) << 63
    cyr_define(re.fast, re.id, pages, answers)

# A walk from match to match through a text, with one of the two engines
class _Run:
    s: str
    start: int                      # where the first match may begin, in characters
    stop: int                       # the end of the text for this walk
    size: int                       # the same in bytes
    ascii: bool                     # bytes and characters are the same
    mode: int = 0                   # 1: only at the start, 2: only up to the end, 4: the next match must not be empty at its start (see re.h)
    fast: bool = False
    begun: bool = False
    # re.h: all places are bytes
    at: int = 0                     # look further from here
    spans: list[int]                # start and end of the matches found ahead
    n: int = 0
    k: int = 0                      # the present one is number k - 1
    more: bool = True
    b0: int = 0                     # byte b0 is character c0
    c0: int = 0
    # the matcher here, and places in characters
    m: _Matcher? = None
    a: int = 0
    b: int = 0
    slots: list[int] = []           # as in _Matcher: the groups of the present match

    def __init__(self, s: str, pos: int, endpos: int, room: int):
        self.s = s
        self.start = pos
        self.stop = min(endpos, len(s))
        self.size = len(s.encode())
        self.ascii = self.size == len(s)
        self.spans = [0] * (2 * room)

def _first(re: Pattern, r: _Run):
    r.begun = True
    # a match at one place with groups needs the second engine anyway
    r.fast = len(re.fast) > 0 and not (r.mode & 1 and re.groups > 0 and r.ascii) and not (re.anchored and r.mode & 1 == 0)
    if r.fast:
        r.at = r.start
        if not r.ascii:
            r.at = _byte(r.s, r.start)
            r.size = _byte(r.s, r.stop)
            r.b0, r.c0 = r.at, r.start
        else: r.size = r.stop
    else: _slowly(re, r, r.start)
# Goes on with the matcher in this file, from character `at`
def _slowly(re: Pattern, r: _Run, at: int):
    r.fast = False
    m = re._matcher(r.s, r.stop)
    m.whole = r.mode & 2 != 0
    m.floor = at if r.mode & 4 else -1
    m.slots[3] = at
    r.m = m
    r.slots = m.slots

# Finds the next match; its place is in r then
def _next(re: Pattern, r: _Run) -> bool:
    if r.start > r.stop: return False       # endpos in front of pos: no match, not even an empty one
    if not r.begun: _first(re, r)
    if r.fast:
        if r.k == r.n:
            if not r.more: return False
            most = len(r.spans) // 2
            if r.k > 0 and most < 256:
                most *= 4
                r.spans = [0] * (2 * most)
            got = cyr_matches(re.fast, re.id, r.s, r.at, r.size, r.mode, r.spans, most)
            for every in (False, True):
                if got == -2:
                    _define(re, r.s, r.at, every)
                    got = cyr_matches(re.fast, re.id, r.s, r.at, r.size, r.mode, r.spans, most)
            if got < 0:
                _slowly(re, r, r.at if r.ascii else r.c0 + _characters(r, r.b0, r.at))
                return _next(re, r)
            r.n, r.k = got, 0
            # fewer than asked for: no more, or a character in the way that is not known yet
            r.more = r.mode & 1 == 0 and got > 0
            if got == 0: return False
            r.at = r.spans[2 * got - 1]
            r.mode = r.mode | 4 if r.spans[2 * got - 2] == r.at else r.mode & ~4
        r.k += 1
        return True
    if m := r.m:
        at = m.slots[3]
        if not _search(re, m, at, r.mode & 1 != 0): return False
        r.a, r.b = m.slots[2], m.slots[3]
        m.floor = r.b if r.a == r.b else -1
        return True
    return False

# Start and end of the present match as the engine counts, in bytes or characters, and the text between two such places
@inline
def _from(r: _Run) -> int: return r.spans[2 * r.k - 2] if r.fast else r.a
@inline
def _to(r: _Run) -> int: return r.spans[2 * r.k - 1] if r.fast else r.b
def _cut(r: _Run, a: int, b: int) -> str: return r.s[a:b] if r.ascii or not r.fast else r.s.encode()[a:b].decode()
def _characters(r: _Run, a: int, b: int) -> int:
    d = r.s.encode()
    return _count(d, a, b)
@inline
def _whole(r: _Run) -> str: return _cut(r, _from(r), _to(r))

# Sets r.a and r.b, in characters, and with `groups` the slots of the groups
def _places(re: Pattern, r: _Run, groups: bool):
    if not r.fast: return
    a, b = _from(r), _to(r)
    r.a, r.b = a, b
    if not r.ascii:
        r.a = r.c0 + _characters(r, r.b0, a)
        r.b = r.a + _characters(r, a, b)
        r.b0, r.c0 = a, r.a
    if groups and re.frame:
        if not r.slots: r.slots = [-1] * (2 * re.groups + 4)
        r.slots[1], r.slots[2], r.slots[3] = re.final, r.a, r.b
        for k, x in enumerate(re.frame): r.slots[k + 4] = r.a + x if x >= 0 else r.b + x + 1
    elif groups:
        # The matcher here looks at the same match again: it has to start and to end at the known places, so that it finds the same way through the
        # pattern. Characters of a text that is not ASCII are far away; there it gets the match alone, with its neighbours for ^, $ and \b.
        if m := r.m:
            if not r.ascii: r.m = None
        if r.m is None:
            if r.ascii: r.m = re._matcher(r.s, r.stop)
            else:
                lo, hi = _move(r.s, a, -1), min(_move(r.s, b, 2), r.size)
                r.m = re._matcher(_cut(r, lo, hi), r.stop)
        if m := r.m:
            m.whole = True
            at = r.a if r.ascii else int(a > 0)
            m.limit = at + r.b - r.a
            if not _search(re, m, at, True): raise RuntimeError(f"re: the engines do not agree about {re.pattern!r}")
            r.slots = m.slots
            if not r.ascii:
                for k in range(2, 2 * re.groups + 4):
                    if m.slots[k] >= 0: m.slots[k] += r.a - at
# The text of group g of the present match, "" when it took no part
def _group(re: Pattern, r: _Run, g: int) -> str:
    if g == 1: _places(re, r, True)
    return r.s[r.slots[2 * g + 2]:r.slots[2 * g + 3]] if r.slots[2 * g + 3] >= 0 else ""

# sub() with a fixed text, all in bytes. Gives up when the engine does: r.fast is False then.
def _replace(re: Pattern, r: _Run, new: list[u8], count: int) -> (str, int):
    out: list[u8] = []
    d = r.s.encode()
    last, done = 0, 0
    while _next(re, r):
        if not r.fast: return ("", 0)
        n = r.n
        if count > 0 and done + n > count: n = count - done
        end = r.spans[2 * n - 1]
        need = len(out) + end - last + n * len(new)
        if done == 0: need = max(need, min(r.size + 64, need * 64))
        elif need > len(out) + len(out) // 2: need += need // 2
        out.reserve(need)
        for i in range(n):
            out += d[last:r.spans[2 * i]]
            out += new
            last = r.spans[2 * i + 1]
        done += n
        r.k = r.n
        if done == count: break
    if done == 0: return (r.s, 0)
    out.reserve(len(out) + r.size - last)
    out += d[last:r.size]
    return (out.decode(), done)

# A replacement text: texts[0] group[0] texts[1] group[1] ... texts[-1]
class _Template:
    texts: list[str]
    groups: list[int]

    def __init__(self, re: Pattern, src: str):
        self.texts = []
        self.groups = []
        if "\\" not in src:
            self.texts.append(src)
            return
        p = _Parser(src, [ord(c) for c in src], 0)
        text = ""
        while p.i < len(p.cs):
            at = p.i
            c = p.next()
            if c != 92:
                while p.i < len(p.cs) and p.cs[p.i] != 92: p.i += 1
                text += src[at:p.i]
                continue
            c = p.peek()
            if c < 0: raise p.fail("bad escape (end of pattern)", 1)
            g = -1
            if c == 103:
                p.i += 1
                if not p.eat("<"): raise p.fail("missing <")
                name = p.name(">")
                if all(x in "0123456789" for x in name):
                    g = int(name) if len(name) < 10 else 1 << 30
                    if g > re.groups: raise p.fail(f"invalid group reference {name}", len(name) + 1)
                else:
                    p.check_name(name)
                    g = re.groupindex.get(name) ?? -1
                    if g < 0: raise IndexError(f"unknown group name {name!r}")
            elif c == 48:
                p.i += 1
                while p.i - at < 4 and p.peek() >= 48 and p.peek() < 56: p.i += 1
                text += chr(int(src[at + 1:p.i], 8) & 255)
            elif c > 48 and c <= 57:
                p.i += 1
                d = p.peek()
                if d >= 48 and d <= 57:
                    p.i += 1
                    if c < 56 and d < 56 and p.peek() >= 48 and p.peek() < 56:
                        p.i += 1
                        text += chr(p.octal(at))
                        continue
                g = int(src[at + 1:p.i])
                if g > re.groups: raise p.fail(f"invalid group reference {g}", p.i - at - 1)
            elif c < 128 and _is_word(c) and c != 95:
                k = "abfnrtv".find(chr(c))
                p.i += 1
                if k < 0: raise p.fail(f"bad escape \\{chr(c)}", 2)
                text += "\a\b\f\n\r\t\v"[k]
            else:
                p.i += 1
                text += chr(c) if c == 92 else "\\" + chr(c)
            if g >= 0:
                self.texts.append(text)
                self.groups.append(g)
                text = ""
        self.texts.append(text)

    # `slots` has the start and end of each group from index `at` on
    def fill(self, s: str, slots: list[int], at: int) -> str:
        if not self.groups: return self.texts[0]
        out: list[str] = []
        for k, g in enumerate(self.groups):
            out.append(self.texts[k])
            if slots[at + 2 * g + 1] >= 0: out.append(s[slots[at + 2 * g]:slots[at + 2 * g + 1]])
        out.append(self.texts[-1])
        return "".join(out)

# ---------------------------------------------------------------- module functions

# A compiled pattern. Those of the last texts are kept (see re.h), so that re.sub("a+", "b", s) in a loop compiles only once.
class _Kept:
    text: str
    flags: int
    pattern: Pattern
def compile(pattern: str, flags: int = 0) -> Pattern:
    k = cyr_known(pattern, flags)
    if k is not None and k.text == pattern and k.flags == flags: return k.pattern
    r = _compile(pattern, flags)
    cyr_keep(pattern, flags, _Kept(pattern, flags, r))
    return r
# The places of the groups in patterns such as {{(.*?)}} and (\d{4})-(\d\d): when all parts in front of a place have a fixed width, it lies that
# far behind the start of the match (0, 1, 2 ...), and when all parts behind it have one, that far in front of the end (-1, -2, -3 ...).
class _Borders:
    p: _Parser
    at: list[int]
    found: int = 0
    last: int = -1
    # `left` and `right`: the distances of this part from the start and the end of the match, -1 when they are not fixed
    def put(self, q: _Node, left: int, right: int):
        match q:
            case Seq(items):
                widths = [self.fixed(x) for x in items]
                for k, x in enumerate(items): self.put(x, self.sum(left, widths[:k]), self.sum(right, widths[k + 1:]))
            case Group(n, item):
                w = self.fixed(item)
                start = left if left >= 0 else -1 - right - w if right >= 0 and w >= 0 else -(1 << 60)
                end = left + w if left >= 0 and w >= 0 else -1 - right if right >= 0 else -(1 << 60)
                self.put(item, left, right)
                if start == -(1 << 60) or end == -(1 << 60): return
                self.at[2 * n - 2], self.at[2 * n - 1] = start, end
                self.found += 1
                self.last = n
            case _: pass                # groups in here may take no part or several times: they are not counted, so the frame is not used
    def fixed(self, q: _Node) -> int:
        lo, hi = self.p.width(q)
        return lo if lo == hi and lo < 1 << 40 else -1
    def sum(self, at: int, widths: list[int]) -> int: return -1 if at < 0 or -1 in widths else at + sum(widths)

def _compile(pattern: str, flags: int) -> Pattern:
    p = _Parser(pattern, [ord(c) for c in pattern], flags)
    root = p.alternatives(True)
    if p.i < len(p.cs): raise p.fail("unbalanced parenthesis")
    for g, at in p.conds:
        if g >= p.groups: raise _error(f"invalid group reference {g}", pattern, at)
    c = _Compiler(p)
    c.slots = 2 * p.groups + 2
    any = _First(any=True)
    c.put(root, any)
    c.emit(_Op.Match)
    r = Pattern(pattern, p.flags, p.groups - 1, p.names, c.code, c.tab, c.wide, c.sets, c.slots, c.ids, False)
    for q in c.code:
        if q.op == _Op.Ref or q.op == _Op.Cond: r.refs = True
    r.first = c.first_table(c.first(root, any))
    r.tab = c.tab
    k = 0
    while c.code[k].op == _Op.Save: k += 1
    r.anchored = c.code[k].op == _Op.TextStart
    start: list[str] = []
    while c.code[k].op == _Op.Char:
        start.append(chr(c.code[k].x))
        k += 1
    r.prefix = "".join(start)
    lean = _Lean(p)
    r.fast = lean.program(root)
    r.asked = lean.asked
    r.id = cyr_id()
    if r.groups > 0 and len(r.fast) > 0:
        f = _Borders(p, [0] * (2 * r.groups))
        f.put(root, 0, 0)
        if f.found == r.groups: r.frame, r.final = f.at, f.last
    return r

def _pattern(p, flags: int) -> Pattern:
    if isinstance(p, Pattern): return p
    else: return compile(p, flags)

# In all of these `pattern` is a text or a compiled Pattern; see the methods of Pattern.
def match(pattern, s: str, flags: int = 0) -> Match?: return _pattern(pattern, flags).match(s)
def fullmatch(pattern, s: str, flags: int = 0) -> Match?: return _pattern(pattern, flags).fullmatch(s)
def search(pattern, s: str, flags: int = 0) -> Match?: return _pattern(pattern, flags).search(s)
def finditer(pattern, s: str, flags: int = 0) -> Iterator[Match]: return _pattern(pattern, flags).finditer(s)
def findall(pattern, s: str, flags: int = 0) -> list[str]: return _pattern(pattern, flags).findall(s)
def findall_groups(pattern, s: str, flags: int = 0) -> list[list[str]]: return _pattern(pattern, flags).findall_groups(s)
def sub(pattern, repl, s: str, count: int = 0, flags: int = 0) -> str: return _pattern(pattern, flags).sub(repl, s, count)
def subn(pattern, repl, s: str, count: int = 0, flags: int = 0) -> (str, int): return _pattern(pattern, flags).subn(repl, s, count)
def split(pattern, s: str, maxsplit: int = 0, flags: int = 0) -> list[str]: return _pattern(pattern, flags).split(s, maxsplit)

# The text as a pattern that matches exactly this text
def escape(s: str) -> str: return "".join(["\\" + c if c in "()[]{}?*+-|^$\\.&~# \t\n\r\x0b\x0c" else c for c in s])
