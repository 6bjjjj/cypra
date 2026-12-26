# Reads JSON straight into the values of a program, without a tree of json.Value. The caller asks for what it expects:
#
#     r = Reader(data)                      # bytes, UTF-8
#     for key in r.members():               # an object; the value of each key has to be read, or skipped, inside of the loop
#         if key == "x": x = r.number()
#         else: r.skip()
#     r.finish()                            # nothing but white space may follow
#
# r.elements() goes through an array in the same way. Whatever is not JSON, or not what was asked for, raises ValueError.

class Reader:
    data: list[u8]
    i: int = 0

    def fail(self, what: str) -> ValueError: return ValueError(f"expected {what} at byte {self.i}")

    # The next byte that is not white space, 0 at the end
    @inline
    def peek(self) -> u8:
        d = self.data
        i = self.i
        while i < len(d) and (d[i] == 32 or d[i] == 10 or d[i] == 13 or d[i] == 9): i += 1
        self.i = i
        return d[i] if i < len(d) else 0

    @inline
    def expect(self, c: u8):
        if self.peek() != c: raise self.fail(repr(chr(int(c))))
        self.i += 1

    def members(self) -> Iterator[str]:
        self.expect(123)
        if self.peek() == 125:
            self.i += 1
            return
        while True:
            key = self.key()
            self.expect(58)
            yield key
            if self.peek() == 44: self.i += 1
            else: break
        self.expect(125)

    # The places 0, 1, 2 ... of an array
    def elements(self) -> Iterator[int]:
        self.expect(91)
        if self.peek() == 93:
            self.i += 1
            return
        n = 0
        while True:
            yield n
            n += 1
            if self.peek() == 44: self.i += 1
            else: break
        self.expect(93)

    # The bytes of a string between its quotes, as they are
    def span(self) -> (int, int):
        self.expect(34)
        d = self.data
        start = self.i
        i = start
        while i < len(d) and d[i] != 34:
            if d[i] < 32: raise self.fail("a string without control characters")
            i += 2 if d[i] == 92 else 1
        if i >= len(d): raise self.fail("the end of the string")
        self.i = i + 1
        return start, i

    def key(self) -> str:
        start, end = self.span()
        return self.data[start:end].decode()

    def number(self) -> float:
        d = self.data
        self.peek()
        start = self.i
        i = start
        neg = i < len(d) and d[i] == 45
        if neg: i += 1
        first = i
        m = 0
        while i < len(d) and 48 <= d[i] <= 57:
            m = m *% 10 +% (int(d[i]) - 48)
            i += 1
        if i == first or (d[first] == 48 and i > first + 1): raise self.fail("a number")
        digits = i - first
        exp = 0
        if i < len(d) and d[i] == 46:
            i += 1
            point = i
            while i < len(d) and 48 <= d[i] <= 57:
                m = m *% 10 +% (int(d[i]) - 48)
                i += 1
            if i == point: raise self.fail("a digit")
            exp = point - i
            digits -= exp
        if i < len(d) and d[i] | 32 == 101:
            i += 1
            if i < len(d) and (d[i] == 45 or d[i] == 43): i += 1
            if i == len(d) or not 48 <= d[i] <= 57: raise self.fail("a digit")
            while i < len(d) and 48 <= d[i] <= 57: i += 1
            self.i = i
            return float(d[start:i].decode())
        self.i = i
        if digits <= 18 and m <= 9007199254740992 and exp >= -22:      # both are exact, so that one division rounds correctly
            x = float(m) / POWERS[-exp]
            return -x if neg else x
        return float(d[start:i].decode())

    def skip(self):
        match self.peek():
            case 123:
                for _ in self.members(): self.skip()
            case 91:
                for _ in self.elements(): self.skip()
            case 34: self.span()
            case 116: self.word(b"true")
            case 102: self.word(b"false")
            case 110: self.word(b"null")
            case _: self.number()

    def word(self, w: list[u8]):
        if self.data[self.i:self.i + len(w)] != w: raise self.fail("a value")
        self.i += len(w)

    def finish(self):
        self.peek()
        if self.i < len(self.data): raise self.fail("the end")

POWERS = [10.0 ** i for i in range(23)]
