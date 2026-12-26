# Reading and writing CSV, the text format of spreadsheets.
#
#     import csv
#     for row in csv.reader(open("people.csv")): print(row[0], len(row))
#     for row in csv.DictReader("name,age\nAli,30\n"): print(row["name"], int(row["age"]))
#     with open("out.csv", "w", newline="") as f:           # csv writes the ends of lines itself
#         w = csv.writer(f)
#         w.writerow(["id", "note"])
#         w.writerows([["1", "a, b"], ["2", "say \"hi\""]])
#
# Differences from Python: the fields that are read are always str; a reader with QUOTE_NONNUMERIC, which gives numbers in Python, is refused. A reader takes an open file, a list or
# iterator of lines, or a str, which is the whole text. A row to write is a tuple or a list; a list with values of different types
# has to be written in the call: w.writerow(["a", 1, 2.5]).
# records(text) is not in Python: it reads like reader(text), but makes no list for every row.
# There are no registered dialects: give the options to the functions. DictReader drops fields beyond the header.
# to_text(rows) returns the CSV text of some rows, with "\n" at the end of each.

QUOTE_MINIMAL = 0       # quote a field when it needs it
QUOTE_ALL = 1
QUOTE_NONNUMERIC = 2    # quote everything that is not a number
QUOTE_NONE = 3          # never quote, use the escape character

# What cannot be read or written
class Error(Exception): pass

class _Format:
    delimiter: str
    quotechar: str
    escapechar: str     # "": none
    doublequote: bool
    skipinitialspace: bool
    quoting: int
    strict: bool
    lineterminator: str

    def check(self) -> _Format:
        if len(self.delimiter) != 1: raise TypeError("\"delimiter\" must be a 1-character string")
        if len(self.quotechar) > 1: raise TypeError("\"quotechar\" must be a 1-character string")
        if len(self.escapechar) > 1: raise TypeError("\"escapechar\" must be a 1-character string")
        if not self.quotechar and self.quoting != QUOTE_NONE: raise TypeError("quotechar must be set if quoting enabled")
        return self

    # Is this the usual form, which _Fast reads and _put_text writes? The delimiter and the quote as numbers, -1 when quotes mean nothing; (0, 0): no
    def usual(self) -> (int, int):
        d, q = ord(self.delimiter), ord(self.quotechar) if self.quotechar and self.quoting != QUOTE_NONE else -1
        if self.escapechar or not self.doublequote or self.skipinitialspace or d > 127 or q > 127 or d in (10, 13) or q in (10, 13) or d == q: return (0, 0)
        return (d, q)

# The bytes a to b of a text as a text; plain: it is ASCII, so the places of its bytes are those of its characters
@inline
def _cut(text: str, d: list[u8], plain: bool, a: int, b: int) -> str: return text[a:b] if plain else d[a:b].decode()

# Reads records of the usual form out of a text, which may be a single line
class _Fast:
    delim: int
    quote: int          # -1: quotes mean nothing
    text: str = ""
    plain: bool = False # is it known to be ASCII, and long?
    i: int = 0          # the place behind the last record, in bytes
    width: int = 0      # so many fields had the last record: the next one has as many, mostly

    def open(self, text: str):
        self.text = text
        # A text knows both lengths, nearly always: no look at its bytes, since a file is read line by line, and a short line is not worth more
        self.plain = len(text.encode()) >= 200 and len(text) == len(text.encode())

    # The fields of the record at byte `at`; self.i is behind it then. None: it needs the careful reader, because a quoted field goes on behind
    # its quotes or never ends, or because of a lone carriage return.
    def record(self, at: int) -> list[str]?:
        text, plain, quotes = self.text, self.plain, self.quote >= 0
        delim, quote = u8(self.delim), u8(self.quote if quotes else 0)
        d = text.encode()
        n = len(d)
        row: list[str] = []
        row.reserve(self.width)
        i = at
        if i == n or d[i] != 10 and d[i] != 13:
            while True:
                if quotes and i < n and d[i] == quote:
                    # two quotes stand for one
                    i += 1
                    start = i
                    while i < len(d) and d[i] != quote: i += 1
                    if i == n: return None
                    i += 1
                    if i == n or d[i] != quote: row.append(_cut(text, d, plain, start, i - 1))
                    else:
                        s = _cut(text, d, plain, start, i)
                        while True:
                            i += 1
                            start = i
                            while i < len(d) and d[i] != quote: i += 1
                            if i == n: return None
                            i += 1
                            if i == n or d[i] != quote: break
                            s += _cut(text, d, plain, start, i)
                        row.append(s + _cut(text, d, plain, start, i - 1))
                else:
                    start = i
                    while i < len(d) and d[i] != delim and d[i] != 10 and d[i] != 13: i += 1
                    row.append(_cut(text, d, plain, start, i))
                if i == n or d[i] != delim: break
                i += 1
        if i < n:
            if d[i] == 13: i += 1
            if i == n or d[i] != 10: return None
            i += 1
        self.i = i
        self.width = len(row)
        return row

enum _State: StartRecord, StartField, Escaped, EscapedEnd, InField, InQuotes, EscapedInQuotes, QuoteInQuotes, AfterRecord

class _Parser:
    fmt: _Format
    row: list[str] = []
    text: str = ""              # of the field in work
    state: _State = _State.StartRecord
    carried: bool = False       # behind an escaped line end: the record goes on until a line end or a delimiter comes, also beyond the end of the text

    def save(self):
        self.carried = False
        self.row.append(self.text)
        self.text = ""

    # One line with its end. True when the row is complete.
    def feed(self, line: str) -> bool:
        fmt = self.fmt
        if self.state == _State.StartRecord:
            self.row = []
            if not (fmt.quotechar and fmt.quotechar in line) and not (fmt.escapechar and fmt.escapechar in line) and not fmt.skipinitialspace:
                # nothing special in it: this is nearly every line of nearly every file
                body = line.removesuffix("\n").removesuffix("\r")
                if "\r" not in body and "\n" not in body:
                    if body: self.row = body.split(fmt.delimiter)
                    return True
        n = len(line)
        delim = ord(fmt.delimiter)
        quote = ord(fmt.quotechar) if fmt.quotechar else -1
        esc = ord(fmt.escapechar) if fmt.escapechar else -1
        i = 0
        while i < n:
            c = ord(line[i])
            end = c == 10 or c == 13
            match self.state:
                case StartRecord:
                    if end:
                        self.state = _State.AfterRecord
                        i += 1
                    else: self.state = _State.StartField
                    continue
                case StartField:
                    if end:
                        self.save()
                        self.state = _State.AfterRecord
                    elif c == quote and fmt.quoting != QUOTE_NONE: self.state = _State.InQuotes
                    elif c == esc: self.state = _State.Escaped
                    elif c == 32 and fmt.skipinitialspace: pass
                    elif c == delim: self.save()
                    else:
                        self.state = _State.InField
                        continue
                case Escaped:
                    self.text += line[i]
                    self.state = _State.EscapedEnd if end else _State.InField
                case EscapedEnd:
                    self.state = _State.InField
                    self.carried = True
                    continue
                case InField:
                    if end:
                        self.save()
                        self.state = _State.AfterRecord
                    elif c == esc:
                        self.state = _State.Escaped
                        self.carried = False
                    elif c == delim:
                        self.save()
                        self.state = _State.StartField
                    else:
                        j = i + 1
                        while j < n:
                            c = ord(line[j])
                            if c == delim or c == esc or c == 10 or c == 13: break
                            j += 1
                        self.text += line[i:j]
                        i = j
                        continue
                case InQuotes:
                    if c == esc: self.state = _State.EscapedInQuotes        # (first, in case both are the same character)
                    elif c == quote: self.state = _State.QuoteInQuotes if fmt.doublequote else _State.InField
                    else:
                        j = line.find(fmt.quotechar, i)
                        if j < 0: j = n
                        if esc >= 0:
                            k = line.find(fmt.escapechar, i)
                            if k >= 0 and k < j: j = k
                        self.text += line[i:j]
                        i = j
                        continue
                case EscapedInQuotes:
                    self.text += line[i]
                    self.state = _State.InQuotes
                case QuoteInQuotes:
                    if c == quote:
                        self.text += fmt.quotechar
                        self.state = _State.InQuotes
                    elif c == delim:
                        self.save()
                        self.state = _State.StartField
                    elif end:
                        self.save()
                        self.state = _State.AfterRecord
                    elif fmt.strict: raise Error(f"'{fmt.delimiter}' expected after '{fmt.quotechar}'")
                    else:
                        self.text += line[i]
                        self.state = _State.InField
                case AfterRecord:
                    if not end: raise Error("new-line character seen in unquoted field")
            i += 1
        # the end of the line
        match self.state:
            case StartField | InField | QuoteInQuotes:
                if self.carried: return False
                self.save()
            case Escaped:
                self.text += "\n"
                self.state = _State.InField
                return False
            case EscapedInQuotes:
                self.text += "\n"
                self.state = _State.InQuotes
                return False
            case InQuotes | EscapedEnd: return False    # goes on in the next line
            case StartRecord | AfterRecord: pass
        self.state = _State.StartRecord
        return True

    # A row that the end of the input cut off
    def last(self) -> bool:
        if self.state == _State.StartRecord or not self.text and self.state != _State.InQuotes: return False
        if self.fmt.strict: raise Error("unexpected end of data")
        self.save()
        return True

def _lines(text: str) -> Iterator[str]:
    at = 0
    while at < len(text):
        i = text.find("\n", at) + 1
        if i == 0: i = len(text)
        yield text[at:i]
        at = i

# The rows of a file, of lines or of a text, one list of fields per row. A quoted field may contain line breaks. An
# empty line gives an empty list.
def reader(source, delimiter: str = ",", quotechar: str = "\"", escapechar: str = "", doublequote: bool = True, skipinitialspace: bool = False,
        quoting: int = QUOTE_MINIMAL, strict: bool = False) -> Iterator[list[str]]:
    if quoting == QUOTE_NONNUMERIC: raise ValueError("csv.reader gives texts only: read without QUOTE_NONNUMERIC and use float() for the fields that are numbers")
    p = _Parser(_Format(delimiter, quotechar, escapechar, doublequote, skipinitialspace, quoting, strict, "").check())
    delim, quote = p.fmt.usual()
    fast = _Fast(delim, quote)
    if isinstance(source, str):
        at, size = 0, len(source.encode())
        fast.open(source)
        copied = 0
        while at < size:
            row = fast.record(at) if delim > 0 else None
            if row is not None:
                at = fast.i
                yield row
                continue
            # line by line until the record is complete; a text with many such records is read like this to its end, so that the rest of it is
            # not copied again and again
            done = False
            copied += size - at
            for line in _lines(source if at == 0 else source.encode()[at:].decode()):
                at += len(line.encode())
                if p.feed(line):
                    yield p.row
                    if delim > 0 and copied <= 4 * size:
                        done = True
                        break
            if not done: break
    else:
        for line in source:
            if delim > 0 and p.state == _State.StartRecord:
                fast.open(line)
                row = fast.record(0)
                if row is not None and fast.i == len(line.encode()):
                    yield row
                    continue
            if p.feed(line): yield p.row
    if p.last(): yield p.row

# A record of records(): its fields by number, cut out of the text when they are asked for
class Record:
    text: str
    delim: int
    quote: int                  # -1: quotes mean nothing
    plain: bool                 # the text is ASCII, so the places of its bytes are those of its characters
    at: list[int]               # the start and the end of each field in bytes; ~start when two quotes stand for one in it
    n: int = 0                  # so many fields
    next: int = 0               # the place behind the record
    row: list[str]? = None      # the fields, when this is a record for the careful reader

    def __len__(self) -> int:
        row = self.row
        return self.n if row is None else len(row)

    def __getitem__(self, i: int) -> str:
        row = self.row
        if row is not None: return row[i]
        if i < 0: i += self.n
        if i < 0 or i >= self.n: raise IndexError("list index out of range")
        a, b = self.at[2 * i], self.at[2 * i + 1]
        if a >= 0: return self.text[a:b] if self.plain else self.text.encode()[a:b].decode()
        q = chr(self.quote)
        return self.text.encode()[~a:b].decode().replace(q + q, q)

    # All fields, which stay when the next record comes
    def fields(self) -> list[str]: return [self[i] for i in range(len(self))]
    def __iter__(self) -> Iterator[str]:
        for i in range(len(self)): yield self[i]

    # Finds the fields of the record at self.next like _Fast.record(). False: it needs the careful reader.
    def find(self) -> bool:
        d, at, quotes = self.text.encode(), self.at, self.quote >= 0
        delim, quote = u8(self.delim), u8(self.quote if quotes else 0)
        i, k, n = self.next, 0, len(d)
        if i == n or d[i] != 10 and d[i] != 13:
            while True:
                if k + 2 > len(at): at.extend([0] * (len(at) + 16))
                if quotes and i < n and d[i] == quote:
                    i += 1
                    start = i
                    doubled = False
                    while True:
                        while i < len(d) and d[i] != quote: i += 1
                        if i == n: return False
                        i += 1
                        if i == n or d[i] != quote: break
                        doubled = True
                        i += 1
                    at[k] = ~start if doubled else start
                    at[k + 1] = i - 1
                else:
                    at[k] = i
                    while i < len(d) and d[i] != delim and d[i] != 10 and d[i] != 13: i += 1
                    at[k + 1] = i
                k += 2
                if i == n or d[i] != delim: break
                i += 1
        if i < n:
            if d[i] == 13: i += 1
            if i == n or d[i] != 10: return False
            i += 1
        self.n = k // 2
        self.next = i
        return True

# The records of a text with the same fields as those of reader(), but without memory for rows and fields: one Record serves all of them. It is
# valid until the next one comes; r[i] and r.fields() are texts that stay.
#     for r in csv.records(text): total += float(r[2])
def records(text: str, delimiter: str = ",", quotechar: str = "\"", escapechar: str = "", doublequote: bool = True, skipinitialspace: bool = False,
        quoting: int = QUOTE_MINIMAL, strict: bool = False) -> Iterator[Record]:
    delim, quote = _Format(delimiter, quotechar, escapechar, doublequote, skipinitialspace, quoting, strict, "").check().usual()
    size = len(text.encode())
    r = Record(text, delim, quote, len(text) == size, [0] * 16)
    if delim > 0 and quoting != QUOTE_NONNUMERIC:
        while r.next < size and r.find(): yield r
        if r.next >= size: return
    for row in reader(text if r.next == 0 else text.encode()[r.next:].decode(), delimiter, quotechar, escapechar, doublequote, skipinitialspace, quoting, strict):
        r.row = row
        yield r

# Rows as dicts from the name of the column to the field. Without `fieldnames` the first row has the names. Fields that a
# short row lacks are `restval`. Empty lines are skipped.
def DictReader(source, fieldnames: list[str]? = None, restval: str = "", delimiter: str = ",", quotechar: str = "\"", escapechar: str = "",
        doublequote: bool = True, skipinitialspace: bool = False, quoting: int = QUOTE_MINIMAL, strict: bool = False) -> DictRows:
    rows = reader(source, delimiter, quotechar, escapechar, doublequote, skipinitialspace, quoting, strict)
    names = fieldnames ?? next(rows, [])
    return DictRows(names, rows, restval)

class DictRows:
    fieldnames: list[str]
    rows: Iterator[list[str]]
    restval: str
    def __iter__(self) -> Iterator[dict[str, str]]:
        for row in self.rows:
            if not row: continue
            d: dict[str, str] = {}
            for i, name in enumerate(self.fieldnames): d[name] = row[i] if i < len(row) else self.restval
            yield d

def _is_number(x) -> bool:
    if isinstance(x, (int, float, f32, i8, i16, i32, u8, u16, u32, u64)): return True
    else: return False

# A row as texts
def _cells(row) -> list[str]:
    if isinstance(row, vartuple): return [_text(x) for x in row]
    elif isinstance(row, tuple): return _tuple_cells(row)
    else: return [_text(x) for x in row]
def _tuple_cells(row) -> list[str]:
    if isinstance(row, ((),)): return []
    else: return [_text(row[0])] + _tuple_cells(row[1:])
# Which of them are numbers
def _numbers(row) -> list[bool]:
    if isinstance(row, vartuple): return [_is_number(x) for x in row]
    elif isinstance(row, ((),)): return []
    elif isinstance(row, tuple): return [_is_number(row[0])] + _numbers(row[1:])
    else: return [_is_number(x) for x in row]
def _format(row, fmt: _Format) -> str:
    delim, quote = fmt.usual()
    if delim > 0 and quote > 0 and fmt.lineterminator in ("\n", "\r\n") and fmt.quoting != QUOTE_NONE:
        out: list[u8] = []
        out.reserve(120)
        _put_row(out, row, delim, quote, fmt.quoting)
        for c in fmt.lineterminator: out.append(u8(ord(c)))
        return out.decode()
    return _slow_format(row, fmt)
def _put_row(out: list[u8], row, delim: int, quote: int, quoting: int):
    if isinstance(row, tuple) and not isinstance(row, vartuple): _put_cells(out, row, 0, delim, quote, quoting)
    else:
        k = 0
        for x in row:
            _put_cell(out, x, k, delim, quote, quoting)
            k += 1
        if k == 1 and len(out) == 0: out.extend([u8(quote), u8(quote)])      # a single empty field
def _put_cells(out: list[u8], row, k: int, delim: int, quote: int, quoting: int):
    if isinstance(row, ((),)):
        if k == 1 and len(out) == 0: out.extend([u8(quote), u8(quote)])
    else:
        _put_cell(out, row[0], k, delim, quote, quoting)
        _put_cells(out, row[1:], k + 1, delim, quote, quoting)
def _put_cell(out: list[u8], x, k: int, delim: int, quote: int, quoting: int):
    if k > 0: out.append(u8(delim))
    if x is None: _put_text(out, "", delim, quote, quoting)
    else: _put_some(out, x, delim, quote, quoting)
def _put_some(out: list[u8], x, delim: int, quote: int, quoting: int):
    if isinstance(x, bool): _put_text(out, x, delim, quote, quoting)
    elif isinstance(x, (int, i8, i16, i32, u8, u16, u32)):
        # a number needs no quotes unless the delimiter is a part of it
        if quoting == QUOTE_ALL or delim == 45 or quote == 45 or 48 <= delim <= 57 or 48 <= quote <= 57: _put_text(out, x, delim, quote, quoting)
        else: out += str(x).encode()
    else: _put_text(out, x, delim, quote, quoting)
def _put_text(out: list[u8], x, delim: int, quote: int, quoting: int):
    d = _text(x).encode()
    n = len(d)
    i = 0
    if not (quoting == QUOTE_ALL or quoting == QUOTE_NONNUMERIC and not _is_number(x)):
        while i < n and int(d[i]) != delim and int(d[i]) != quote and d[i] != 10 and d[i] != 13: i += 1
        if i == n:
            out += d
            return
    out.append(u8(quote))
    for c in d:
        out.append(c)
        if int(c) == quote: out.append(c)
    out.append(u8(quote))
def _slow_format(row, fmt: _Format) -> str: return _line(_cells(row), _numbers(row) if fmt.quoting == QUOTE_NONNUMERIC else [], fmt)
def _line(row: list[str], numbers: list[bool], fmt: _Format) -> str:
    delim = ord(fmt.delimiter)
    quote = ord(fmt.quotechar) if fmt.quotechar else -1
    esc = ord(fmt.escapechar) if fmt.escapechar else -1
    ends = fmt.lineterminator if fmt.lineterminator != "\n" and fmt.lineterminator != "\r\n" else ""
    out: list[str] = []
    for j, s in enumerate(row):
        quoted = fmt.quoting == QUOTE_ALL or fmt.quoting == QUOTE_NONNUMERIC and not numbers[j]
        special = False         # needs quotes, or escapes
        for i in range(len(s)):
            c = ord(s[i])
            if c == delim or c == quote or c == esc or c == 10 or c == 13 or ends and s[i] in ends:
                special = True
                break
        if special and (fmt.quoting == QUOTE_NONE or esc >= 0 or not fmt.doublequote):
            t = ""
            for c in s:
                k = ord(c)
                if k == quote and fmt.quoting != QUOTE_NONE and fmt.doublequote:
                    quoted = True
                    t += c
                elif k == esc or k == quote or fmt.quoting == QUOTE_NONE and (k == delim or k == 10 or k == 13 or c in ends):
                    if esc < 0: raise Error("need to escape, but no escapechar set")
                    t += fmt.escapechar
                elif k == delim or k == 10 or k == 13 or c in ends: quoted = True
                t += c
            s = t
        elif special:
            quoted = True
            if fmt.quotechar in s: s = s.replace(fmt.quotechar, fmt.quotechar + fmt.quotechar)
        elif not s and len(row) == 1:
            if fmt.quoting == QUOTE_NONE: raise Error("single empty field record must be quoted")
            quoted = True
        out.append(f"{fmt.quotechar}{s}{fmt.quotechar}" if quoted else s)
    return fmt.delimiter.join(out) + fmt.lineterminator

# str(x), and "" for None
def _text(x) -> str:
    if x is None: return ""
    return str(x)

# Writes rows to a file, or to any object with a method write(text: str).
class writer[W]:
    file: W
    delimiter: str = ","
    quotechar: str = "\""
    escapechar: str = ""
    doublequote: bool = True
    quoting: int = 0
    lineterminator: str = "\r\n"

    def _fmt(self) -> _Format: return _Format(self.delimiter, self.quotechar, self.escapechar, self.doublequote, False, self.quoting, False, self.lineterminator).check()
    def writerow(self, row: Items): self.file.write(_format(row, self._fmt()))
    def writerows(self, rows: Items): _write_rows(self.file, rows, self._fmt())

def _write_rows(file, rows, fmt: _Format):
    if isinstance(rows, vartuple):
        for row in rows: file.write(_format(row, fmt))
    elif isinstance(rows, ((),)): return
    elif isinstance(rows, tuple):
        file.write(_format(rows[0], fmt))
        _write_rows(file, rows[1:], fmt)
    else:
        for row in rows: file.write(_format(row, fmt))

# The text that a writer would produce for these rows
def to_text(rows, delimiter: str = ",", quotechar: str = "\"", escapechar: str = "", doublequote: bool = True, quoting: int = QUOTE_MINIMAL,
        lineterminator: str = "\n") -> str:
    fmt = _Format(delimiter, quotechar, escapechar, doublequote, False, quoting, False, lineterminator).check()
    return "".join([_format(row, fmt) for row in rows])

# Writes dicts as rows, with the columns in the order of `fieldnames`. Missing keys are written as `restval`; other keys
# raise ValueError unless extrasaction is "ignore".
class DictWriter[W]:
    file: W
    fieldnames: list[str]
    restval: str = ""
    extrasaction: str = "raise"
    delimiter: str = ","
    quotechar: str = "\""
    escapechar: str = ""
    doublequote: bool = True
    quoting: int = 0
    lineterminator: str = "\r\n"

    def _fmt(self) -> _Format: return _Format(self.delimiter, self.quotechar, self.escapechar, self.doublequote, False, self.quoting, False, self.lineterminator).check()
    def writeheader(self): self.file.write(_format(self.fieldnames, self._fmt()))
    # `row` is a dict or a json.Value; a dict with values of different types has to be written in the call
    def writerow(self, row: Items):
        keys = _keys(row)
        if self.extrasaction == "raise":
            wrong = [repr(k) for k in keys if k not in self.fieldnames]
            if wrong: raise ValueError(f"dict contains fields not in fieldnames: {", ".join(wrong)}")
        texts, numbers = _values(row)
        at = [keys.index(k) if k in keys else -1 for k in self.fieldnames]
        self.file.write(_line([texts[i] if i >= 0 else self.restval for i in at], [i >= 0 and numbers[i] for i in at], self._fmt()))
    def writerows(self, rows: Items):
        if isinstance(rows, vartuple):
            for row in rows: self.writerow(row)
        elif isinstance(rows, ((),)): return
        elif isinstance(rows, tuple):
            self.writerow(rows[0])
            self.writerows(rows[1:])
        else:
            for row in rows: self.writerow(row)
# The keys and the values of a dict, which may be a tuple of pairs
def _keys(row) -> list[str]:
    if isinstance(row, ((),)): return []
    elif isinstance(row, tuple): return [row[0][0]] + _keys(row[1:])
    else: return list(row.keys())
def _values(row) -> (list[str], list[bool]):
    if isinstance(row, ((),)): return ([], [])
    elif isinstance(row, tuple):
        t, n = _values(row[1:])
        return ([_text(row[0][1])] + t, [_is_number(row[0][1])] + n)
    else: return ([_text(x) for x in row.values()], [_is_number(x) for x in row.values()])
