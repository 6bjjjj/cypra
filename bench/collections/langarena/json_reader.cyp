# Reads a JSON text piece by piece straight into data of the program, without a tree of values in between. The module json has nothing like it yet.
#
#     r = Reader(text)
#     while r.member():                      # goes through the members of an object
#         if r.key_is("x"): x = r.number()
#         else: r.skip()                     # every value has to be read or skipped
#     while r.element(): ...                 # goes through the elements of a list
POWERS = [1.0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22]

class Reader:
    d: list[u8]                              # the text, then a 0
    i: int = 0
    key: int = 0                             # where the last key begins and ends
    key_end: int = 0

    def __init__(self, text: str):
        self.d = text.encode()
        self.d.append(0)

    def fail(self, what: str) -> ValueError: return ValueError(f"{what} at byte {self.i}")

    def peek(self) -> u8:                    # the next character that is not white space
        while self.d[self.i] <= 32 and self.d[self.i] != 0: self.i += 1
        return self.d[self.i]

    # The start of a container or the comma before the next element; false at its end
    def _more(self, open: int, close: int) -> bool:
        c = self.peek()
        if c == open:
            self.i += 1
            if self.peek() != close: return True
        elif c == ord(","):
            self.i += 1
            return True
        elif c != close: raise self.fail("',' or the end expected")
        self.i += 1
        return False

    def element(self) -> bool: return self._more(ord("["), ord("]"))
    def member(self) -> bool:
        if not self._more(ord("{"), ord("}")): return False
        self.key, self.key_end = self.string()
        if self.peek() != ord(":"): raise self.fail("':' expected")
        self.i += 1
        return True

    def key_is(self, name: str) -> bool:
        if self.key_end - self.key != len(name): return False
        for k in range(len(name)):
            if self.d[self.key + k] != ord(name[k]): return False
        return True

    def string(self) -> (int, int):          # the range of its bytes, escapes as they are
        if self.peek() != ord('"'): raise self.fail("a text expected")
        i = start = self.i + 1
        while self.d[i] != ord('"'):
            if self.d[i] == ord("\\"): i += 1
            if self.d[i] < 32: raise self.fail("a text without end")
            i += 1
        self.i = i + 1
        return start, i

    def number(self) -> float:
        first = self.peek()
        d, start = self.d, self.i
        i = start + 1 if first == ord("-") else start
        m = digits = scale = 0
        while 48 <= d[i] <= 57:
            m = m *% 10 +% (int(d[i]) - 48)
            i += 1
        digits = i - start
        if d[i] == ord("."):
            i += 1
            point = i
            while 48 <= d[i] <= 57:
                m = m *% 10 +% (int(d[i]) - 48)
                i += 1
            scale = i - point
            digits += scale
        if digits == 0: raise self.fail("a number expected")
        exact = digits <= 18 and m <= 9007199254740992 and scale <= 22
        if d[i] == ord("e") or d[i] == ord("E"):
            exact = False
            i += 1
            while d[i] == ord("+") or d[i] == ord("-") or 48 <= d[i] <= 57: i += 1
        self.i = i
        if not exact: return float(d[start:i].decode())
        x = float(m) / POWERS[scale]         # both are exact, so that one division rounds correctly
        return -x if first == ord("-") else x

    def skip(self):
        c = self.peek()
        if c == ord('"'): self.string()
        elif c == ord("{"):
            while self.member(): self.skip()
        elif c == ord("["):
            while self.element(): self.skip()
        elif c == ord("-") or 48 <= c <= 57: self.number()
        else:                                # true, false, null
            start = self.i
            while 97 <= self.d[self.i] <= 122: self.i += 1
            if self.i == start: raise self.fail("a value expected")
