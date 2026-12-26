# Files in memory: StringIO for text and BytesIO for bytes, with the methods of Python's.
#
#     import io
#     out = io.StringIO()
#     print("a", 1, file=out)
#     out.write("b\n")
#     print(out.getvalue())
#     for line in io.StringIO("x\ny\n"): print(line.strip())
#     b = io.BytesIO(data);  b.seek(4);  head = b.read(2)
#
# io.open is the built-in function open. There are no TextIOWrapper, BufferedReader and the like: open() returns ready files.

SEEK_SET = 0
SEEK_CUR = 1
SEEK_END = 2
DEFAULT_BUFFER_SIZE = 8192

class UnsupportedOperation(OSError): pass

def _target(offset: int, whence: int, pos: int, size: int) -> int:
    if whence == 0:
        if offset < 0: raise ValueError(f"negative seek value {offset}")
        return offset
    if whence == 1: return max(pos + offset, 0)
    if whence == 2: return max(size + offset, 0)
    raise ValueError(f"invalid whence ({whence}, should be 0, 1 or 2)")

class StringIO:
    _text: str = ""
    _new: list[str] = []            # written at the end and not yet a part of _text
    _size: int = 0                  # characters of both
    _pos: int = 0
    closed: bool = False
    _ends: str? = "\n"              # what ends a line; "": each of \n, \r and \r\n; None: the same, and they become \n when they are written
    def __init__(self, initial_value: str = "", newline: str? = "\n"):
        if newline is not None and newline not in ("", "\n", "\r", "\r\n"): raise ValueError(f"illegal newline value: {newline!r}")
        self._ends = newline
        self._text = self._written(initial_value)
        self._size = len(self._text)
    # The text that is kept when s is written
    def _written(self, s: str) -> str:
        ends = self._ends
        if ends is None: return s.replace("\r\n", "\n").replace("\r", "\n")
        return s.replace("\n", ends) if ends == "\r" or ends == "\r\n" else s
    def _whole(self) -> str:
        if self.closed: raise ValueError("I/O operation on closed file")
        if self._new:
            self._text += "".join(self._new)
            self._new.clear()
        return self._text
    def getvalue(self) -> str: return self._whole()
    def write(self, s: str) -> int:
        if self.closed: raise ValueError("I/O operation on closed file")
        given = len(s)
        if self._ends != "\n": s = self._written(s)
        n = len(s)
        if self._pos == self._size: self._new.append(s)
        elif n:
            t = self._whole()
            if self._pos > self._size: t += "\0" * (self._pos - self._size)
            self._text = t[:self._pos] + s + t[self._pos + n:]
            self._size = len(self._text)
            self._pos += n
            return given
        self._size += n
        self._pos += n
        return given
    def writelines(self, lines):
        for s in lines: self.write(s)
    def read(self, size: int? = -1) -> str:
        t = self._whole()
        n = size ?? -1
        r = t[self._pos:] if n < 0 else t[self._pos:self._pos + n]
        self._pos += len(r)
        return r
    # The next line with its end, "" at the end of the text
    def readline(self, size: int = -1) -> str:
        t = self._whole()
        if self._pos >= self._size: return ""
        end = _line_end(t, self._pos, self._ends ?? "\n")
        if size >= 0: end = min(end, self._pos + size)
        r = t[self._pos:end]
        self._pos = end
        return r
    def readlines(self) -> list[str]: return [line for line in self]
    def __iter__(self) -> Iterator[str]:
        while True:
            line = self.readline()
            if not line: return
            yield line
    def __next__(self) -> str:
        line = self.readline()
        if not line: raise StopIteration()
        return line
    def seek(self, offset: int, whence: int = 0) -> int:
        self._whole()
        if whence != 0 and offset != 0: raise OSError("Can't do nonzero cur-relative seeks")
        self._pos = _target(offset, whence, self._pos, self._size)
        return self._pos
    def tell(self) -> int: return self._pos
    def truncate(self, size: int? = None) -> int:
        n = size ?? self._pos
        self._text = self._whole()[:n]
        self._size = len(self._text)
        return n
    def flush(self): pass
    def close(self): self.closed = True
    def readable(self) -> bool: return True
    def writable(self) -> bool: return True
    def seekable(self) -> bool: return True
    def isatty(self) -> bool: return False
    def __enter__(self) -> StringIO: return self
    def __exit__(self): self.close()

class BytesIO:
    _data: list[u8] = []
    _pos: int = 0
    closed: bool = False
    def __init__(self, initial_bytes: list[u8] = b""): self._data = initial_bytes[:]
    def _open(self) -> list[u8]:
        if self.closed: raise ValueError("I/O operation on closed file.")
        return self._data
    def getvalue(self) -> list[u8]: return self._open()[:]
    # The bytes themselves, not a copy
    def getbuffer(self) -> list[u8]: return self._open()
    def write(self, b: list[u8]) -> int:
        d = self._open()
        n = len(b)
        if self._pos == len(d): d.extend(b)
        elif n:
            while len(d) < self._pos: d.append(0)
            for i in range(n):
                if self._pos + i < len(d): d[self._pos + i] = b[i]
                else: d.append(b[i])
        self._pos += n
        return n
    def writelines(self, lines):
        for b in lines: self.write(b)
    def read(self, size: int? = -1) -> list[u8]:
        d = self._open()
        n = size ?? -1
        r = d[self._pos:] if n < 0 else d[self._pos:self._pos + n]
        self._pos += len(r)
        return r
    def read1(self, size: int? = -1) -> list[u8]: return self.read(size)
    def readinto(self, b: list[u8]) -> int:
        r = self.read(len(b))
        for i in range(len(r)): b[i] = r[i]
        return len(r)
    def readline(self, size: int = -1) -> list[u8]:
        d = self._open()
        i = self._pos
        end = len(d) if size < 0 else min(len(d), i + size)
        while i < end and d[i] != 10: i += 1
        r = d[self._pos:min(i + 1, end)]
        self._pos += len(r)
        return r
    def readlines(self) -> list[list[u8]]: return [line for line in self]
    def __iter__(self) -> Iterator[list[u8]]:
        while True:
            line = self.readline()
            if not line: return
            yield line
    def __next__(self) -> list[u8]:
        line = self.readline()
        if not line: raise StopIteration()
        return line
    def seek(self, offset: int, whence: int = 0) -> int:
        self._pos = _target(offset, whence, self._pos, len(self._open()))
        return self._pos
    def tell(self) -> int: return self._pos
    def truncate(self, size: int? = None) -> int:
        n = size ?? self._pos
        d = self._open()
        if n < len(d): del d[n:]
        return n
    def flush(self): pass
    def close(self): self.closed = True
    def readable(self) -> bool: return True
    def writable(self) -> bool: return True
    def seekable(self) -> bool: return True
    def isatty(self) -> bool: return False
    def __enter__(self) -> BytesIO: return self
    def __exit__(self): self.close()
