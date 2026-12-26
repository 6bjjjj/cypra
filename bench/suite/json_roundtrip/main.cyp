# json_roundtrip: a hand-written JSON parser and printer.
# Reads input.json, then ROUNDS times: parse it, count the values and add up the numbers, print the document again
# compactly, parse that text and print it once more. Both compact texts must be equal. The printer escapes like Python's
# json.dumps(ensure_ascii=True), so the compact text is pure ASCII.

ROUNDS = 3

enum Json:
    Null
    Bool(value: bool)
    Int(value: int)
    Float(value: float)
    Str(value: str)
    Arr(items: list[Json])
    Obj(fields: dict[str, Json])


class ParseError(ValueError):
    pass


SIMPLE_ESCAPES = {'"': '"', "\\": "\\", "/": "/", "b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t"}
ESCAPED = {'"': '\\"', "\\": "\\\\", "\n": "\\n", "\r": "\\r", "\t": "\\t", "\b": "\\b", "\f": "\\f"}


class Parser:
    def __init__(self, text: str):
        self.text = text
        self.pos = 0

    def fail(self, what: str):
        raise ParseError(f"{what} at position {self.pos}")

    def parse(self) -> Json:
        value = self.value()
        self.skip_whitespace()
        if self.pos != len(self.text):
            self.fail("extra data")
        return value

    def skip_whitespace(self):
        text = self.text
        while self.pos < len(text) and text[self.pos] in " \t\n\r":
            self.pos += 1

    def value(self) -> Json:
        self.skip_whitespace()
        if self.pos >= len(self.text):
            self.fail("unexpected end")
        c = self.text[self.pos]
        if c == "{":
            return self.object()
        if c == "[":
            return self.array()
        if c == '"':
            return Json.Str(self.string())
        if c == "t":
            self.literal("true")
            return Json.Bool(True)
        if c == "f":
            self.literal("false")
            return Json.Bool(False)
        if c == "n":
            self.literal("null")
            return Json.Null
        return self.number()

    def literal(self, word: str):
        if not self.text.startswith(word, self.pos):
            self.fail(f"expected {word}")
        self.pos += len(word)

    def object(self) -> Json:
        self.pos += 1
        fields: dict[str, Json] = {}
        self.skip_whitespace()
        if self.text[self.pos] == "}":
            self.pos += 1
            return Json.Obj(fields)
        while True:
            self.skip_whitespace()
            if self.text[self.pos] != '"':
                self.fail("expected a key")
            key = self.string()
            self.skip_whitespace()
            if self.text[self.pos] != ":":
                self.fail("expected ':'")
            self.pos += 1
            fields[key] = self.value()
            self.skip_whitespace()
            c = self.text[self.pos]
            self.pos += 1
            if c == "}":
                return Json.Obj(fields)
            if c != ",":
                self.fail("expected ',' or '}'")

    def array(self) -> Json:
        self.pos += 1
        items: list[Json] = []
        self.skip_whitespace()
        if self.text[self.pos] == "]":
            self.pos += 1
            return Json.Arr(items)
        while True:
            items.append(self.value())
            self.skip_whitespace()
            c = self.text[self.pos]
            self.pos += 1
            if c == "]":
                return Json.Arr(items)
            if c != ",":
                self.fail("expected ',' or ']'")

    def string(self) -> str:
        text = self.text
        self.pos += 1
        start = self.pos
        parts: list[str] = []
        while True:
            c = text[self.pos]
            if c == '"':
                break
            if c == "\\":
                parts.append(text[start:self.pos])
                parts.append(self.escape())
                start = self.pos
            elif c < " ":
                self.fail("control character in string")
            else:
                self.pos += 1
        chunk = text[start:self.pos]
        self.pos += 1
        if not parts:
            return chunk
        parts.append(chunk)
        return "".join(parts)

    def escape(self) -> str:
        text = self.text
        c = text[self.pos + 1]
        self.pos += 2
        simple = SIMPLE_ESCAPES.get(c)
        if simple is not None:
            return simple
        if c != "u":
            self.fail("bad escape")
        code = int(text[self.pos:self.pos + 4], 16)
        self.pos += 4
        if 0xD800 <= code < 0xDC00 and text.startswith("\\u", self.pos):
            low = int(text[self.pos + 2:self.pos + 6], 16)
            if 0xDC00 <= low < 0xE000:
                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                self.pos += 6
        return chr(code)

    def number(self) -> Json:
        text = self.text
        start = self.pos
        if text[self.pos] == "-":
            self.pos += 1
        self.digits()
        is_float = False
        if self.pos < len(text) and text[self.pos] == ".":
            is_float = True
            self.pos += 1
            self.digits()
        if self.pos < len(text) and text[self.pos] in "eE":
            is_float = True
            self.pos += 1
            if self.pos < len(text) and text[self.pos] in "+-":
                self.pos += 1
            self.digits()
        lexeme = text[start:self.pos]
        if is_float:
            return Json.Float(float(lexeme))
        return Json.Int(int(lexeme))

    def digits(self):
        text = self.text
        start = self.pos
        while self.pos < len(text) and text[self.pos].isdigit():
            self.pos += 1
        if self.pos == start:
            self.fail("expected a digit")


def escape_char(c: str) -> str:
    escaped = ESCAPED.get(c)
    if escaped is not None:
        return escaped
    code = ord(c)
    if code < 0x10000:
        return f"\\u{code:04x}"
    code -= 0x10000
    return f"\\u{0xD800 + (code >> 10):04x}\\u{0xDC00 + (code & 0x3FF):04x}"


def dump_string(s: str, out: list[str]):
    out.append('"')
    start = 0
    for i, c in enumerate(s):
        if c < " " or c > "~" or c == '"' or c == "\\":
            if start < i:
                out.append(s[start:i])
            out.append(escape_char(c))
            start = i + 1
    if start == 0:
        out.append(s)
    elif start < len(s):
        out.append(s[start:])
    out.append('"')


def dump(value: Json, out: list[str]):
    match value:
        case Null:
            out.append("null")
        case Bool(b):
            out.append("true" if b else "false")
        case Int(n):
            out.append(str(n))
        case Float(x):
            out.append(repr(x))
        case Str(s):
            dump_string(s, out)
        case Arr(items):
            out.append("[")
            for i, item in enumerate(items):
                if i > 0:
                    out.append(",")
                dump(item, out)
            out.append("]")
        case Obj(fields):
            out.append("{")
            first = True
            for key, item in fields.items():
                if not first:
                    out.append(",")
                first = False
                dump_string(key, out)
                out.append(":")
                dump(item, out)
            out.append("}")


def to_json(value: Json) -> str:
    out: list[str] = []
    dump(value, out)
    return "".join(out)


class Stats:
    objects: int = 0
    arrays: int = 0
    strings: int = 0
    numbers: int = 0
    bools: int = 0
    nulls: int = 0
    total: float = 0.0


def walk(value: Json, stats: Stats):
    match value:
        case Null:
            stats.nulls += 1
        case Bool(_):
            stats.bools += 1
        case Int(n):
            stats.numbers += 1
            stats.total += n
        case Float(x):
            stats.numbers += 1
            stats.total += x
        case Str(_):
            stats.strings += 1
        case Arr(items):
            stats.arrays += 1
            for item in items:
                walk(item, stats)
        case Obj(fields):
            stats.objects += 1
            for item in fields.values():
                walk(item, stats)


def main():
    with open("input.json", encoding="utf-8") as f:
        text = f.read()
    total_length = 0
    stats = Stats()
    compact = ""
    for _ in range(ROUNDS):
        doc = Parser(text).parse()
        stats = Stats()
        walk(doc, stats)
        compact = to_json(doc)
        again = to_json(Parser(compact).parse())
        if again != compact:
            raise ValueError("the second round trip changed the document")
        total_length += len(compact)
    values = stats.objects + stats.arrays + stats.strings + stats.numbers + stats.bools + stats.nulls
    print(f"input {len(text)} chars, {ROUNDS} rounds")
    print(f"values {values}: objects {stats.objects}, arrays {stats.arrays}, strings {stats.strings}, "
          f"numbers {stats.numbers}, bools {stats.bools}, nulls {stats.nulls}")
    print(f"sum of numbers {stats.total:.3f}")
    print(f"compact length {len(compact)}, all rounds {total_length}")
    print(f"head {compact[:72]}")
    print(f"tail {compact[-72:]}")


if __name__ == "__main__":
    main()
