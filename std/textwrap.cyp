# Breaking paragraphs into lines, and indenting or dedenting blocks of text.
#
#     import textwrap
#     for line in textwrap.wrap("The quick brown fox jumps over the lazy dog.", width=20): print(line)
#     print(textwrap.dedent("""
#         indented in the source,
#         flush left when printed"""))
#
# As in Python; the options of wrap(), fill() and shorten() are the fields of TextWrapper.

_SPACES = "\t\n\x0b\x0c\r "

class TextWrapper:
    width: int = 70
    initial_indent: str = ""            # before the first line, and before all others
    subsequent_indent: str = ""
    expand_tabs: bool = True
    replace_whitespace: bool = True     # every white space character becomes a space
    fix_sentence_endings: bool = False  # two spaces after a sentence
    break_long_words: bool = True       # words that do not fit on a line are cut
    drop_whitespace: bool = True        # at the start and end of lines
    break_on_hyphens: bool = True
    tabsize: int = 8
    max_lines: int? = None              # the last line then ends with the placeholder
    placeholder: str = " [...]"

    def fill(self, text: str) -> str: return "\n".join(self.wrap(text))

    def wrap(self, text: str) -> list[str]:
        if self.expand_tabs: text = _expand(text, self.tabsize)
        if self.replace_whitespace: text = "".join([" " if c in _SPACES else c for c in text])
        chunks = _split(text, self.break_on_hyphens)
        if self.fix_sentence_endings:
            for i in range(len(chunks) - 1):
                space = chunks[i + 1]
                if space == " " and _ends_sentence(chunks[i]): chunks[i + 1] = "  "
        return self._lines(chunks)

    def _lines(self, chunks: list[str]) -> list[str]:
        lines: list[str] = []
        if self.width <= 0: raise ValueError(f"invalid width {self.width} (must be > 0)")
        most = self.max_lines ?? 0
        if self.max_lines is not None:
            indent = self.subsequent_indent if most > 1 else self.initial_indent
            if len(indent) + len(self.placeholder.lstrip()) > self.width: raise ValueError("placeholder too large for max width")
        chunks.reverse()                # so that taking the next one is pop()
        while chunks:
            indent = self.subsequent_indent if lines else self.initial_indent
            width = self.width - len(indent)
            if self.drop_whitespace and lines and not chunks[-1].strip(): chunks.pop()
            line: list[str] = []
            size = 0
            while chunks:
                k = len(chunks[-1])
                if size + k > width: break
                line.append(chunks.pop())
                size += k
            if chunks and len(chunks[-1]) > width:
                self._long_word(chunks, line, size, width)
                size = sum(len(c) for c in line)
            if self.drop_whitespace and line and not line[-1].strip(): size -= len(line.pop())
            if not line: continue
            if self.max_lines is None or len(lines) + 1 < most or (not chunks or self.drop_whitespace and len(chunks) == 1 and not chunks[0].strip()) and size <= width:
                lines.append(indent + "".join(line))
                continue
            # the last line that is allowed, but not the end of the text
            while line:
                if line[-1].strip() and size + len(self.placeholder) <= width:
                    lines.append(indent + "".join(line) + self.placeholder)
                    return lines
                size -= len(line.pop())
            if lines:
                before = lines[-1].rstrip()
                if len(before) + len(self.placeholder) <= self.width:
                    lines[-1] = before + self.placeholder
                    return lines
            lines.append(indent + self.placeholder.lstrip())
            return lines
        return lines

    # A chunk that does not even fit on a line of its own
    def _long_word(self, chunks: list[str], line: list[str], size: int, width: int):
        room = 1 if width < 1 else width - size
        if self.break_long_words:
            end = room
            chunk = chunks[-1]
            if self.break_on_hyphens and len(chunk) > room:
                hyphen = chunk[:max(room, 0)].rfind("-")
                if hyphen > 0 and any(c != "-" for c in chunk[:hyphen]): end = hyphen + 1
            line.append(chunk[:end])
            if len(chunk) <= end: chunks.pop()
            else: chunks[-1] = chunk[end:]
        elif not line: line.append(chunks.pop())

def _expand(text: str, tabsize: int) -> str:
    if "\t" not in text: return text
    out: list[str] = []
    col = 0
    for c in text:
        if c == "\t":
            k = tabsize - col % tabsize if tabsize > 0 else 0
            out.append(" " * k)
            col += k
        else:
            out.append(c)
            col = 0 if c == "\n" or c == "\r" else col + 1
    return "".join(out)

def _letter(c: str) -> bool: return c.isalpha()
def _word(c: str) -> bool: return c.isalnum() or c == "_"
def _word_or_mark(c: str) -> bool: return c in "!\"'&.,?" or _word(c)

# Is there a dash of two or more hyphens at i, between words?
def _dash(s: str, i: int) -> int:
    if i == 0 or not _word_or_mark(s[i - 1]): return 0
    j = i
    while j < len(s) and s[j] == "-": j += 1
    return j - i if j - i >= 2 and j < len(s) and _word(s[j]) else 0

# Pieces that stay together: white space, dashes and words, which end behind a hyphen between letters.
def _split(s: str, hyphens: bool) -> list[str]:
    out: list[str] = []
    n = len(s)
    i = 0
    while i < n:
        j = i
        if s[i] in _SPACES:
            while j < n and s[j] in _SPACES: j += 1
        elif not hyphens:
            while j < n and s[j] not in _SPACES: j += 1
        elif s[i] == "-" and _dash(s, i) > 0: j += _dash(s, i)
        else:
            while True:
                j += 1
                if j == n or s[j] in _SPACES: break
                if s[j] != "-": continue
                k = j + 1
                if k < n and _letter(s[k]) and (k + 1 < n and _letter(s[k + 1]) or k + 2 < n and s[k + 1] == "-" and _letter(s[k + 2])):
                    if k >= 3 and _letter(s[k - 3]) and _letter(s[k - 2]) or k >= 4 and _letter(s[k - 4]) and s[k - 3] == "-" and _word_or_mark(s[k - 2]):
                        j = k
                        break
                if _dash(s, j) > 0: break
        out.append(s[i:j])
        i = j
    return out

# A lower-case letter, then . ! or ?, perhaps followed by a quote
def _ends_sentence(s: str) -> bool:
    k = len(s)
    if k > 0 and (s[k - 1] == "\"" or s[k - 1] == "'"): k -= 1
    return k >= 2 and s[k - 1] in ".!?" and s[k - 2] >= "a" and s[k - 2] <= "z"

# The lines of one paragraph, each at most `width` long, without line ends
def wrap(text: str, width: int = 70, initial_indent: str = "", subsequent_indent: str = "", expand_tabs: bool = True, replace_whitespace: bool = True,
        fix_sentence_endings: bool = False, break_long_words: bool = True, drop_whitespace: bool = True, break_on_hyphens: bool = True,
        tabsize: int = 8, max_lines: int? = None, placeholder: str = " [...]") -> list[str]:
    return TextWrapper(width, initial_indent, subsequent_indent, expand_tabs, replace_whitespace, fix_sentence_endings, break_long_words, drop_whitespace,
        break_on_hyphens, tabsize, max_lines, placeholder).wrap(text)

# The same as one text
def fill(text: str, width: int = 70, initial_indent: str = "", subsequent_indent: str = "", expand_tabs: bool = True, replace_whitespace: bool = True,
        fix_sentence_endings: bool = False, break_long_words: bool = True, drop_whitespace: bool = True, break_on_hyphens: bool = True,
        tabsize: int = 8, max_lines: int? = None, placeholder: str = " [...]") -> str:
    return TextWrapper(width, initial_indent, subsequent_indent, expand_tabs, replace_whitespace, fix_sentence_endings, break_long_words, drop_whitespace,
        break_on_hyphens, tabsize, max_lines, placeholder).fill(text)

# White space collapsed to single spaces, and words dropped from the end until the rest and the placeholder fit
def shorten(text: str, width: int, placeholder: str = " [...]") -> str:
    return TextWrapper(width, max_lines=1, placeholder=placeholder).fill(" ".join(text.split()))

# Takes away the white space that all lines start with. Lines of white space only become empty.
def dedent(text: str) -> str:
    lines = [line if line.strip(" \t") else "" for line in text.split("\n")]
    margin: str? = None
    for line in lines:
        if not line: continue
        k = 0
        while k < len(line) and (line[k] == " " or line[k] == "\t"): k += 1
        if margin is None: margin = line[:k]
        else:
            m = 0
            while m < k and m < len(margin) and line[m] == margin[m]: m += 1
            margin = margin[:m]
    if margin is None or not margin: return "\n".join(lines)
    cut = len(margin)
    return "\n".join([line[cut:] for line in lines])

# Puts `prefix` before every line, or before those for which `predicate` is true. Without one, lines of white space only
# are left alone.
def indent(text: str, prefix: str, predicate: fn(str) -> bool = lambda line: len(line.strip()) > 0) -> str:
    out: list[str] = []
    for line in _keep_ends(text):
        if predicate(line): out.append(prefix)
        out.append(line)
    return "".join(out)

def _keep_ends(s: str) -> list[str]:
    out: list[str] = []
    at = 0
    n = len(s)
    for i in range(n):
        c = s[i]
        if c in "\n\x0b\x0c\x1c\x1d\x1e\x85\u2028\u2029" or c == "\r" and not (i + 1 < n and s[i + 1] == "\n"):
            out.append(s[at:i + 1])
            at = i + 1
    if at < n: out.append(s[at:])
    return out
