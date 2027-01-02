# gzip files, on top of zlib.
#
#     import gzip
#     packed = gzip.compress(data)
#     with gzip.open("log.txt.gz", "rt") as f:
#         for line in f: print(line.strip())
#     with gzip.open("out.gz", "wb") as f: f.write(data)
#
# The modes are "rb", "wb" and "ab" for bytes and "rt", "wt" and "at" for text (UTF-8); the mode has to be written in the call,
# because it decides between the two. The file is read or written as a whole: when it is opened or when it is closed. Damaged data raises
# BadGzipFile, EOFError when it ends too early, or zlib.error, as in Python.

import zlib as _zlib, io as _io, time as _time, bits as _bits, _files
extern def cys_platform() -> str threadsafe

class BadGzipFile(OSError): pass

# mtime: the time that the file notes, in seconds since 1970; now, when it is not given
def compress(data: list[u8], compresslevel: int = 9, mtime: float? = None) -> list[u8]: return _member(data, compresslevel, mtime, "")
def _member(data: list[u8], compresslevel: int, mtime: float?, name: str) -> list[u8]:
    if compresslevel < 0 or compresslevel > 9: raise ValueError("Bad compression level")
    out: list[u8] = [31, 139, 8, 8 if name else 0]
    _bits.append_u32(out, u32(int(mtime ?? _time.time()) & 0xFFFFFFFF))
    out.extend([2 if compresslevel == 9 else 4 if compresslevel == 1 else 0, 255])
    if name:
        out.extend(name.encode())
        out.append(0)
    out.extend(_zlib.compress(data, compresslevel, -15))
    _bits.append_u32(out, u32(_zlib.crc32(data)))
    _bits.append_u32(out, u32(len(data) & 0xFFFFFFFF))
    return out

# The place after the header of a member; EOFError when it ends too early
def _header(b: bytes, at: int) -> int:
    end = len(b)
    if end - at < 2: raise EOFError("Compressed file ended before the end-of-stream marker was reached")
    if b[at] != 31 or b[at + 1] != 139: raise BadGzipFile(f"Not a gzipped file ({b[at:at + 2]!r})")
    if end - at < 10: raise EOFError("Compressed file ended before the end-of-stream marker was reached")
    if b[at + 2] != 8: raise BadGzipFile("Unknown compression method")
    flags = int(b[at + 3])
    p = at + 10
    if flags & 4 and p + 2 <= end: p += 2 + int(_bits.u16_at(b, p))
    for flag in [8, 16]:            # a name and a comment, each closed by a 0
        if flags & flag:
            while p < end and b[p] != 0: p += 1
            p += 1
    if flags & 2: p += 2
    if p > end: raise EOFError("Compressed file ended before the end-of-stream marker was reached")
    return p

# Everything in it, also of several files one behind the other, as Python does it
def decompress(data: bytes) -> bytes:
    out: bytes = []
    at = 0
    while at < len(data):
        p = _header(data, at)
        d = _zlib.decompressobj(-15)
        part = d.decompress(data[p:] if p > 0 else data)
        if not d.eof: raise EOFError("Compressed file ended before the end-of-stream marker was reached")
        end = len(data) - len(d.unused_data)
        if end + 8 > len(data): raise EOFError("Compressed file ended before the end-of-stream marker was reached")
        if int(_bits.u32_at(data, end)) != _zlib.crc32(part): raise BadGzipFile("CRC check failed")
        if int(_bits.u32_at(data, end + 4)) != len(part) & 0xFFFFFFFF: raise BadGzipFile("Incorrect length of data produced")
        at = end + 8
        while at < len(data) and data[at] == 0: at += 1         # zeros may fill up a tape
        if at < len(data) or len(out) > 0: out.extend(part)
        else: return part
    return out

def open(filename, mode: Literal = "rb", compresslevel: int = 9, encoding: str? = None, errors: str? = None, newline: str? = None):
    if not __known(mode): __error("write the mode of gzip.open() in the call: it decides between text and bytes")
    elif "t" in mode: return _text_file(filename, mode.replace("t", ""), compresslevel, encoding ?? "utf-8", errors ?? "strict", newline)
    else: return GzipFile(filename, mode.replace("b", ""), compresslevel)
def _text_file(filename, mode: str, level: int, encoding: str, errors: str, newline: str?) -> _TextFile:
    if newline is not None and newline not in ["", "\n", "\r", "\r\n"]: raise ValueError(f"illegal newline value: {newline}")
    f = GzipFile(filename, mode, level)
    t = _TextFile(f, encoding, errors, newline)
    if mode == "r":
        s = f.read().decode(encoding, errors)
        t._text = _any_newlines(s) if newline is None else s
        t._size = len(t._text)
        t._ends = newline ?? "\n"
    return t

class GzipFile(_io.BytesIO):
    name: str = ""
    mode: str = "r"
    _level: int = 9
    def __init__(self, filename, mode: str = "r", compresslevel: int = 9):
        super().__init__()
        self.name = str(filename)
        self.mode = mode.replace("b", "")
        self._level = compresslevel
        if self.mode not in ["r", "w", "a", "x"]: raise ValueError(f"Invalid mode: {mode!r}")
        if self.mode == "r": self._data = decompress(_files.read_all(self.name))
        else: _files.write_all(self.name, [], self.mode + "b")          # an unusable name is an error now, not at the end
    def close(self):
        if self.closed: return
        if self.mode != "r":
            short = self.name.replace("\\", "/").split("/")[-1]
            _files.write_all(self.name, _member(self._data, self._level, None, short.removesuffix(".gz")), "ab")
        self.closed = True
class _TextFile(_io.StringIO):
    _file: GzipFile
    _encoding: str
    _errors: str
    _newline: str?          # what is written for "\n"
    def __init__(self, f: GzipFile, encoding: str, errors: str, newline: str?):
        super().__init__()
        self._file = f
        self._encoding = encoding
        self._errors = errors
        self._newline = newline
    def close(self):
        if self.closed: return
        if self._file.mode != "r":
            end = self._newline ?? ("\r\n" if cys_platform() == "windows" else "\n")
            s = self.getvalue()
            self._file.write((s if end == "" else s.replace("\n", end)).encode(self._encoding, self._errors))
        self._file.close()
        self.closed = True
