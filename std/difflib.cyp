# Differences between texts and lists, like Python's difflib.
#
#     import difflib
#     print(difflib.get_close_matches("appel", ["ape", "apple", "peach"]))
#     print(difflib.SequenceMatcher(None, "abcd", "bcde").ratio())
#     for line in difflib.unified_diff(old, new, "a.txt", "b.txt", lineterm=""): print(line)
#
# SequenceMatcher takes strings and lists of hashable elements and gives Python's blocks, ratios and opcodes. There is no HtmlDiff.

struct Match:
    a: int
    b: int
    size: int
    def __getitem__(self, i: int) -> int: return [self.a, self.b, self.size][i]
    def __iter__(self) -> list[int]: return [self.a, self.b, self.size]

def _items(x):
    if isinstance(x, str): return list(x)
    else: return x
def SequenceMatcher(isjunk=None, a="", b="", autojunk: bool = True):
    m = Matcher(_items(a), _items(b), autojunk)
    if isjunk is not None: m._junk = {x for x in _items(b) if isjunk(x)}
    m._index()
    return m
class Matcher[T]:
    a: list[T]
    b: list[T]
    autojunk: bool = True
    _junk: set[T] = set()
    _where: dict[T, list[int]] = {}         # positions of the elements of b
    bpopular: set[T] = set()
    _blocks: list[Match]? = None
    def set_seqs(self, a, b):
        self.set_seq1(a)
        self.set_seq2(b)
    def set_seq1(self, a):
        self.a = _items(a)
        self._blocks = None
    def set_seq2(self, b):
        self.b = _items(b)
        self._blocks = None
        self._index()
    def _index(self):
        self._where = {}
        for i, x in enumerate(self.b): self._where.setdefault(x, []).append(i)
        for x in self._junk: self._where.pop(x)
        self.bpopular = set()
        n = len(self.b)
        if self.autojunk and n >= 200:
            most = n // 100 + 1
            self.bpopular = {x for x, at in self._where.items() if len(at) > most}
            for x in self.bpopular: self._where.pop(x)
    def find_longest_match(self, alo: int = 0, ahi: int? = None, blo: int = 0, bhi: int? = None) -> Match:
        ae, be = ahi ?? len(self.a), bhi ?? len(self.b)
        bi, bj, size = alo, blo, 0
        lens: dict[int, int] = {}           # length of the match that ends at a[i - 1] and b[j]
        for i in range(alo, ae):
            new: dict[int, int] = {}
            at = self._where.get(self.a[i])
            if at is not None:
                for j in at:
                    if j < blo: continue
                    if j >= be: break
                    k = lens.get(j - 1, 0) + 1
                    new[j] = k
                    if k > size: bi, bj, size = i - k + 1, j - k + 1, k
            lens = new
        # popular elements next to the match belong to it, then junk
        while bi > alo and bj > blo and self.b[bj - 1] not in self._junk and self.a[bi - 1] == self.b[bj - 1]: bi, bj, size = bi - 1, bj - 1, size + 1
        while bi + size < ae and bj + size < be and self.b[bj + size] not in self._junk and self.a[bi + size] == self.b[bj + size]: size += 1
        while bi > alo and bj > blo and self.b[bj - 1] in self._junk and self.a[bi - 1] == self.b[bj - 1]: bi, bj, size = bi - 1, bj - 1, size + 1
        while bi + size < ae and bj + size < be and self.b[bj + size] in self._junk and self.a[bi + size] == self.b[bj + size]: size += 1
        return Match(bi, bj, size)
    def get_matching_blocks(self) -> list[Match]:
        old = self._blocks
        if old is not None: return old
        todo = [(0, len(self.a), 0, len(self.b))]
        found: list[(int, int, int)] = []
        while todo:
            alo, ahi, blo, bhi = todo.pop()
            m = self.find_longest_match(alo, ahi, blo, bhi)
            if m.size > 0:
                found.append((m.a, m.b, m.size))
                if alo < m.a and blo < m.b: todo.append((alo, m.a, blo, m.b))
                if m.a + m.size < ahi and m.b + m.size < bhi: todo.append((m.a + m.size, ahi, m.b + m.size, bhi))
        found.sort()
        out: list[Match] = []
        i1, j1, k1 = 0, 0, 0
        for i2, j2, k2 in found:
            if i1 + k1 == i2 and j1 + k1 == j2: k1 += k2
            else:
                if k1 > 0: out.append(Match(i1, j1, k1))
                i1, j1, k1 = i2, j2, k2
        if k1 > 0: out.append(Match(i1, j1, k1))
        out.append(Match(len(self.a), len(self.b), 0))
        self._blocks = out
        return out
    # How a becomes b: (what, i1, i2, j1, j2) with "replace", "delete", "insert" or "equal"
    def get_opcodes(self) -> list[(str, int, int, int, int)]:
        i, j = 0, 0
        out: list[(str, int, int, int, int)] = []
        for m in self.get_matching_blocks():
            tag = "replace" if i < m.a and j < m.b else "delete" if i < m.a else "insert" if j < m.b else ""
            if tag: out.append((tag, i, m.a, j, m.b))
            i, j = m.a + m.size, m.b + m.size
            if m.size > 0: out.append(("equal", m.a, i, m.b, j))
        return out
    def get_grouped_opcodes(self, n: int = 3) -> list[list[(str, int, int, int, int)]]:
        codes = self.get_opcodes()
        if not codes: codes = [("equal", 0, 1, 0, 1)]
        t, i1, i2, j1, j2 = codes[0]
        if t == "equal": codes[0] = (t, max(i1, i2 - n), i2, max(j1, j2 - n), j2)
        t, i1, i2, j1, j2 = codes[-1]
        if t == "equal": codes[-1] = (t, i1, min(i2, i1 + n), j1, min(j2, j1 + n))
        out: list[list[(str, int, int, int, int)]] = []
        group: list[(str, int, int, int, int)] = []
        for tag, a1, a2, b1, b2 in codes:
            x1, y1 = a1, b1
            if tag == "equal" and a2 - a1 > 2 * n:
                group.append((tag, a1, min(a2, a1 + n), b1, min(b2, b1 + n)))
                out.append(group)
                group = []
                x1, y1 = max(a1, a2 - n), max(b1, b2 - n)
            group.append((tag, x1, a2, y1, b2))
        if group and not (len(group) == 1 and group[0][0] == "equal"): out.append(group)
        return out
    def ratio(self) -> float: return _ratio(sum([m.size for m in self.get_matching_blocks()]), len(self.a) + len(self.b))
    def quick_ratio(self) -> float:
        counts: dict[T, int] = {}
        for x in self.b: counts[x] = counts.get(x, 0) + 1
        n = 0
        for x in self.a:
            k = counts.get(x, 0)
            counts[x] = k - 1
            if k > 0: n += 1
        return _ratio(n, len(self.a) + len(self.b))
    def real_quick_ratio(self) -> float: return _ratio(min(len(self.a), len(self.b)), len(self.a) + len(self.b))
def _ratio(matches: int, length: int) -> float: return 2.0 * matches / length if length else 1.0

# The best at most n of `possibilities` that are similar to `word`, best first
def get_close_matches(word, possibilities, n: int = 3, cutoff: float = 0.6):
    if n <= 0: raise ValueError(f"n must be > 0: {n!r}")
    if not 0.0 <= cutoff <= 1.0: raise ValueError(f"cutoff must be in [0.0, 1.0]: {cutoff!r}")
    s = SequenceMatcher(None, possibilities[0] if possibilities else word, word)
    out = []
    for x in possibilities:
        s.set_seq1(x)
        if s.real_quick_ratio() >= cutoff and s.quick_ratio() >= cutoff:
            r = s.ratio()
            if r >= cutoff: out.append((r, x))
    out.sort(reverse=True)
    return [x for _, x in out[:n]]

def _range(start: int, stop: int, context: bool) -> str:
    first, n = start + 1, stop - start
    if context:
        if n == 0: first -= 1
        return str(first) if n <= 1 else f"{first},{first + n - 1}"
    if n == 1: return str(first)
    if n == 0: first -= 1
    return f"{first},{n}"
def unified_diff(a: list[str], b: list[str], fromfile: str = "", tofile: str = "", fromfiledate: str = "", tofiledate: str = "", n: int = 3, lineterm: str = "\n") -> Iterator[str]:
    started = False
    for group in SequenceMatcher(None, a, b).get_grouped_opcodes(n):
        if not started:
            started = True
            yield f"--- {fromfile}{chr(9) + fromfiledate if fromfiledate else ''}{lineterm}"
            yield f"+++ {tofile}{chr(9) + tofiledate if tofiledate else ''}{lineterm}"
        first, last = group[0], group[-1]
        yield f"@@ -{_range(first[1], last[2], False)} +{_range(first[3], last[4], False)} @@{lineterm}"
        for tag, i1, i2, j1, j2 in group:
            if tag == "equal":
                for line in a[i1:i2]: yield " " + line
            else:
                if tag != "insert":
                    for line in a[i1:i2]: yield "-" + line
                if tag != "delete":
                    for line in b[j1:j2]: yield "+" + line
def context_diff(a: list[str], b: list[str], fromfile: str = "", tofile: str = "", fromfiledate: str = "", tofiledate: str = "", n: int = 3, lineterm: str = "\n") -> Iterator[str]:
    prefix = {"insert": "+ ", "delete": "- ", "replace": "! ", "equal": "  "}
    started = False
    for group in SequenceMatcher(None, a, b).get_grouped_opcodes(n):
        if not started:
            started = True
            yield f"*** {fromfile}{chr(9) + fromfiledate if fromfiledate else ''}{lineterm}"
            yield f"--- {tofile}{chr(9) + tofiledate if tofiledate else ''}{lineterm}"
        first, last = group[0], group[-1]
        yield "***************" + lineterm
        yield f"*** {_range(first[1], last[2], True)} ****{lineterm}"
        if any(g[0] in ["replace", "delete"] for g in group):
            for tag, i1, i2, _, _ in group:
                if tag != "insert":
                    for line in a[i1:i2]: yield prefix[tag] + line
        yield f"--- {_range(first[3], last[4], True)} ----{lineterm}"
        if any(g[0] in ["replace", "insert"] for g in group):
            for tag, _, _, j1, j2 in group:
                if tag != "delete":
                    for line in b[j1:j2]: yield prefix[tag] + line

# Lines that begin with "- ", "+ ", "  " or "? "; the last kind marks the changes inside of the lines above it
class Differ:
    def compare(self, a: list[str], b: list[str]) -> Iterator[str]:
        m = SequenceMatcher(None, a, b)
        for tag, i1, i2, j1, j2 in m.get_opcodes():
            if tag == "replace":
                for s in _replace(a, i1, i2, b, j1, j2): yield s
            elif tag == "delete":
                for s in a[i1:i2]: yield "- " + s
            elif tag == "insert":
                for s in b[j1:j2]: yield "+ " + s
            else:
                for s in a[i1:i2]: yield "  " + s
def _plain(a: list[str], i1: int, i2: int, b: list[str], j1: int, j2: int) -> list[str]:
    old, new = ["- " + s for s in a[i1:i2]], ["+ " + s for s in b[j1:j2]]
    return new + old if j2 - j1 < i2 - i1 else old + new
def _replace(a: list[str], i1: int, i2: int, b: list[str], j1: int, j2: int) -> list[str]:
    # the pair of similar lines with the best ratio is shown in detail, and so is what lies before and after it
    best, bi, bj = 0.74, -1, -1
    si, sj = -1, -1
    for j in range(j1, j2):
        c = SequenceMatcher(_blank, "", b[j])
        for i in range(i1, i2):
            if a[i] == b[j]:
                if si < 0: si, sj = i, j
                continue
            c.set_seq1(a[i])
            if c.real_quick_ratio() > best and c.quick_ratio() > best and c.ratio() > best: best, bi, bj = c.ratio(), i, j
    if best < 0.75:
        if si < 0: return _plain(a, i1, i2, b, j1, j2) if i1 < i2 and j1 < j2 else ["- " + s for s in a[i1:i2]] + ["+ " + s for s in b[j1:j2]]
        return _part(a, i1, si, b, j1, sj) + ["  " + a[si]] + _part(a, si + 1, i2, b, sj + 1, j2)
    out = _part(a, i1, bi, b, j1, bj)
    marks1, marks2 = "", ""
    for tag, ai, ae, be, bf in SequenceMatcher(_blank, a[bi], b[bj]).get_opcodes():
        n, k = ae - ai, bf - be
        if tag == "replace": marks1, marks2 = marks1 + "^" * n, marks2 + "^" * k
        elif tag == "delete": marks1 += "-" * n
        elif tag == "insert": marks2 += "+" * k
        else: marks1, marks2 = marks1 + " " * n, marks2 + " " * k
    out.append("- " + a[bi])
    m1, m2 = _with_tabs(a[bi], marks1), _with_tabs(b[bj], marks2)
    if m1: out.append(f"? {m1}\n")
    out.append("+ " + b[bj])
    if m2: out.append(f"? {m2}\n")
    return out + _part(a, bi + 1, i2, b, bj + 1, j2)
def _part(a: list[str], i1: int, i2: int, b: list[str], j1: int, j2: int) -> list[str]: return _replace(a, i1, i2, b, j1, j2) if i1 < i2 and j1 < j2 else ["- " + s for s in a[i1:i2]] + ["+ " + s for s in b[j1:j2]]
def _blank(c: str) -> bool: return c == " " or c == "\t"
def _with_tabs(line: str, marks: str) -> str: return "".join([c if m == " " and c.isspace() else m for c, m in zip(line, marks)]).rstrip()
def IS_CHARACTER_JUNK(ch: str, ws: str = " \t") -> bool: return ch in ws
def IS_LINE_JUNK(line: str) -> bool: return line.strip() in ["", "#"]
def ndiff(a: list[str], b: list[str]) -> Iterator[str]: return Differ().compare(a, b)
# One of the two texts of ndiff()
def restore(delta, which: int) -> Iterator[str]:
    want = "- " if which == 1 else "+ "
    for line in delta:
        if line[:2] == "  " or line[:2] == want: yield line[2:]
