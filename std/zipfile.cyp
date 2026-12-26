# zip archives: reading, writing and appending, with the names of Python's zipfile.
#
#     import zipfile
#     with zipfile.ZipFile("out.zip", "w", zipfile.ZIP_DEFLATED) as z:
#         z.write("notes.txt")
#         z.writestr("data/hello.txt", "hi")
#     with zipfile.ZipFile("out.zip") as z:
#         print(z.namelist(), z.read("data/hello.txt").decode())
#         z.extractall("folder")
#
# An archive is read into memory when it is opened, and written when it is closed. `file` is a path or an io.BytesIO.
# Not supported: encrypted members, bzip2 and lzma, archives in several parts, and archives over 4 GB (ZIP64) for writing.

import zlib as _zlib, io as _io, time as _time, _files, os as _os

ZIP_STORED = 0
ZIP_DEFLATED = 8
ZIP_BZIP2 = 12
ZIP_LZMA = 14

class BadZipFile(Exception): pass
class LargeZipFile(Exception): pass

class ZipInfo:
    filename: str = "NoName"
    date_time: (int, int, int, int, int, int) = (1980, 1, 1, 0, 0, 0)
    compress_type: int = 0
    comment: list[u8] = []
    extra: list[u8] = []
    create_system: int = 0
    create_version: int = 20
    extract_version: int = 20
    flag_bits: int = 0
    external_attr: int = 0
    header_offset: int = 0
    CRC: int = 0
    compress_size: int = 0
    file_size: int = 0
    def is_dir(self) -> bool: return self.filename.endswith("/")
    def __repr__(self) -> str:
        s = f"<ZipInfo filename={self.filename!r}"
        if self.compress_type != 0: s += f" compress_type={'deflate' if self.compress_type == 8 else str(self.compress_type)}"
        if self.external_attr >> 16: s += f" filemode='{_mode_text(self.external_attr >> 16)}'"
        elif self.external_attr & 0xFFFF: s += f" external_attr={self.external_attr & 0xFFFF:#x}"
        if not self.is_dir() or self.file_size: s += f" file_size={self.file_size}"
        if (not self.is_dir() or self.compress_size) and (self.compress_type != 0 or self.file_size != self.compress_size): s += f" compress_size={self.compress_size}"
        return s + ">"
def _mode_text(m: int) -> str:
    s = "d" if m & 0o170000 == 0o040000 else "l" if m & 0o170000 == 0o120000 else "-" if m & 0o170000 == 0o100000 else "?"
    for i, c in enumerate("rwxrwxrwx"): s += c if m >> 8 - i & 1 else "-"
    return s

def _u16(b: list[u8], i: int) -> int: return int(b[i]) | int(b[i + 1]) << 8
def _u32(b: list[u8], i: int) -> int: return _u16(b, i) | _u16(b, i + 2) << 16
def _u64(b: list[u8], i: int) -> int: return _u32(b, i) | (_u32(b, i + 4) & 0x7FFFFFFF) << 32
def _le(out: list[u8], v: int, n: int):
    for k in range(n): out.append(u8(v >> 8 * k & 255))

# Where the end record of an archive begins, or -1
def _find_end(b: list[u8]) -> int:
    for i in range(len(b) - 22, max(len(b) - 22 - 65536, 0) - 1, -1):
        if b[i] == 80 and b[i + 1] == 75 and b[i + 2] == 5 and b[i + 3] == 6: return i
    return -1
def is_zipfile(filename) -> bool:
    if isinstance(filename, _io.BytesIO): return _find_end(filename.getbuffer()) >= 0
    else:
        try: return _find_end(_files.read_all(filename)) >= 0
        except OSError: return False

class ZipFile:
    filename: str
    mode: str
    compression: int
    compresslevel: int?
    comment: list[u8] = []
    filelist: list[ZipInfo] = []
    _data: list[u8] = []            # the archive so far, without the directory at its end
    _file: _io.BytesIO? = None
    _by_name: dict[str, int] = {}
    _open: bool = True
    _changed: bool = False
    def __init__(self, file, mode: str = "r", compression: int = 0, allowZip64: bool = True, compresslevel: int? = None):
        if mode not in ["r", "w", "x", "a"]: raise ValueError("ZipFile requires mode 'r', 'w', 'x', or 'a'")
        if compression != 0 and compression != 8: raise NotImplementedError("That compression method is not supported")
        self.mode = mode
        self.compression = compression
        self.compresslevel = compresslevel
        self.filename = ""
        old: list[u8] = []
        if isinstance(file, _io.BytesIO):
            self._file = file
            if mode == "r" or mode == "a": old = file.getvalue()
        else:
            self.filename = str(file)
            if mode == "r" or mode == "a" and _os.path.exists(self.filename): old = _files.read_all(self.filename)
            elif mode == "w" or mode == "x": _files.write_all(self.filename, [], mode + "b")     # an unusable name is an error now
        self._changed = mode == "w" or mode == "x"
        if mode == "r" or old: self._read_directory(old)
    def _read_directory(self, b: list[u8]):
        end = _find_end(b)
        if end < 0:
            if self.mode == "a":
                self._data = b
                return
            raise BadZipFile("File is not a zip file")
        n, size, start = _u16(b, end + 10), _u32(b, end + 12), _u32(b, end + 16)
        self.comment = b[end + 22:end + 22 + _u16(b, end + 20)]
        if (n == 0xFFFF or size == 0xFFFFFFFF or start == 0xFFFFFFFF) and end >= 20 and _u32(b, end - 20) == 0x07064B50:
            z = _u64(b, end - 12)
            if z + 56 <= len(b) and _u32(b, z) == 0x06064B50: n, size, start = _u64(b, z + 32), _u64(b, z + 40), _u64(b, z + 48)
        # something in front of the archive moves everything
        shift = end - size - start if start + size <= end and _u32(b, end - size) == 0x02014B50 and start != end - size and end - size >= 0 else 0
        i = start + shift
        for _ in range(n):
            if i + 46 > len(b) or _u32(b, i) != 0x02014B50: raise BadZipFile("Bad magic number for central directory")
            x = ZipInfo()
            x.create_version, x.create_system = int(b[i + 4]), int(b[i + 5])
            x.extract_version, x.flag_bits, x.compress_type = int(b[i + 6]), _u16(b, i + 8), _u16(b, i + 10)
            t, d = _u16(b, i + 12), _u16(b, i + 14)
            x.date_time = ((d >> 9) + 1980, d >> 5 & 15, d & 31, t >> 11, t >> 5 & 63, (t & 31) * 2)
            x.CRC, x.compress_size, x.file_size = _u32(b, i + 16), _u32(b, i + 20), _u32(b, i + 24)
            a, e, c = _u16(b, i + 28), _u16(b, i + 30), _u16(b, i + 32)
            x.external_attr, x.header_offset = _u32(b, i + 38), _u32(b, i + 42)
            name = b[i + 46:i + 46 + a]
            x.filename = name.decode() if x.flag_bits & 0x800 else "".join([_CP437[int(v)] for v in name])
            x.extra = b[i + 46 + a:i + 46 + a + e]
            x.comment = b[i + 46 + a + e:i + 46 + a + e + c]
            _read_zip64(x)
            x.header_offset += shift
            self._add(x)
            i += 46 + a + e + c
        self._data = b[:start + shift] if self.mode == "a" else b
    def _add(self, x: ZipInfo):
        self._by_name[x.filename] = len(self.filelist)
        self.filelist.append(x)
    def _check(self):
        if not self._open: raise ValueError("Attempt to use ZIP archive that was already closed")

    def namelist(self) -> list[str]: return [x.filename for x in self.filelist]
    def infolist(self) -> list[ZipInfo]: return self.filelist
    def getinfo(self, name: str) -> ZipInfo:
        i = self._by_name.get(name)
        if i is None: raise KeyError(f"There is no item named {name!r} in the archive")
        return self.filelist[i]
    def printdir(self):
        print(f"{'File Name':<46} {'Modified    ':>19} {'Size':>12}")
        for x in self.filelist:
            t = x.date_time
            print(f"{x.filename:<46} {t[0]}-{t[1]:02d}-{t[2]:02d} {t[3]:02d}:{t[4]:02d}:{t[5]:02d} {x.file_size:>12}")

    # `name` is the name of a member or its ZipInfo
    def read(self, name, pwd: list[u8]? = None) -> list[u8]:
        self._check()
        x = self._info(name)
        b = self._data
        i = x.header_offset
        if i + 30 > len(b) or _u32(b, i) != 0x04034B50: raise BadZipFile("Bad magic number for file header")
        if x.flag_bits & 1: raise RuntimeError(f"File {x.filename!r} is encrypted, password required for extraction")
        i += 30 + _u16(b, i + 26) + _u16(b, i + 28)
        raw = b[i:i + x.compress_size]
        if x.compress_type == 8: raw = _zlib.decompress(raw, -15)
        elif x.compress_type != 0: raise NotImplementedError(f"compression type {x.compress_type}")
        if _zlib.crc32(raw) != x.CRC: raise BadZipFile(f"Bad CRC-32 for file {x.filename!r}")
        return raw
    def _info(self, name) -> ZipInfo:
        if isinstance(name, ZipInfo): return name
        else: return self.getinfo(name)
    # The content of a member as a file in memory; with mode "w" a new member, which is added when the file is closed.
    def open(self, name, mode: str = "r", force_zip64: bool = False) -> ZipExtFile:
        self._check()
        if mode == "w":
            if self.mode == "r": raise ValueError("write() requires mode 'w', 'x', or 'a'")
            return ZipExtFile(name if isinstance(name, str) else name.filename, self)
        f = ZipExtFile(self._info(name).filename, None)
        f._data = self.read(name)
        return f
    # The name of the first member that is damaged, or None
    def testzip(self) -> str?:
        for x in self.filelist:
            try: self.read(x)
            except (BadZipFile, _zlib.error): return x.filename
        return None

    # Writes a member to the folder `path` and returns where it is. Names that lead out of the folder are changed.
    def extract(self, member, path=".", pwd: list[u8]? = None) -> str:
        x = self._info(member)
        parts = [_clean(p) for p in x.filename.replace("\\", "/").split("/") if p not in ["", ".", ".."]]
        to = _os.path.join(str(path), *parts) if parts else str(path)
        if x.is_dir():
            _os.makedirs(to, exist_ok=True)
            return to
        if parts: _os.makedirs(_os.path.dirname(to) if _os.path.dirname(to) else ".", exist_ok=True)
        _files.write_all(to, self.read(x))
        return to
    def extractall(self, path=".", members: list[str]? = None, pwd: list[u8]? = None):
        for n in members ?? self.namelist(): self.extract(n, path)

    # Adds a file. A folder is added as an entry without its content.
    def write(self, filename, arcname: str? = None, compress_type: int? = None, compresslevel: int? = None):
        p = str(filename)
        x = ZipInfo()
        name = (arcname ?? p).replace("\\", "/")
        if name[1:2] == ":": name = name[2:]
        x.filename = name.lstrip("/")
        t = _time.localtime(_os.path.getmtime(p))
        x.date_time = (max(t.tm_year, 1980), t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec)
        if _os.path.isdir(p):
            x.filename = x.filename.rstrip("/") + "/"
            x.external_attr = 0o40777 << 16 | 0x10
            self._store(x, [], 0, None)
        else:
            x.external_attr = 0o100666 << 16
            self._store(x, _files.read_all(p), compress_type ?? self.compression, compresslevel ?? self.compresslevel)
    # Adds a member with this content, a text or bytes. `zinfo_or_arcname` is a name or a ZipInfo.
    def writestr(self, zinfo_or_arcname, data, compress_type: int? = None, compresslevel: int? = None):
        x = _new_info(zinfo_or_arcname)
        kind = compress_type ?? (self.compression if isinstance(zinfo_or_arcname, str) else x.compress_type)
        if isinstance(data, str): self._store(x, data.encode(), kind, compresslevel ?? self.compresslevel)
        else: self._store(x, data, kind, compresslevel ?? self.compresslevel)
    def mkdir(self, name: str, mode: int = 511):
        x = _new_info(name.rstrip("/") + "/")
        x.external_attr = (0o40000 | mode) << 16 | 0x10
        self._store(x, [], 0, None)
    def _store(self, x: ZipInfo, data: list[u8], kind: int, level: int?):
        self._check()
        if self.mode == "r": raise ValueError("write() requires mode 'w', 'x', or 'a'")
        if kind != 0 and kind != 8: raise NotImplementedError("That compression method is not supported")
        if x.filename in self._by_name: eprint(f"UserWarning: Duplicate name: {x.filename!r}")
        x.compress_type = kind
        x.CRC = _zlib.crc32(data)
        x.file_size = len(data)
        packed = _zlib.compress(data, level ?? -1, -15) if kind == 8 else data
        x.compress_size = len(packed)
        x.header_offset = len(self._data)
        if any(ord(c) > 127 for c in x.filename): x.flag_bits |= 0x800
        if len(self._data) + len(packed) > 0xFFFFFFF0: raise LargeZipFile("Filesize would require ZIP64 extensions")
        out = self._data
        name = x.filename.encode()
        _le(out, 0x04034B50, 4)
        _le(out, 20, 2)
        _header(out, x)
        _le(out, len(name), 2)
        _le(out, len(x.extra), 2)
        out.extend(name)
        out.extend(x.extra)
        out.extend(packed)
        self._changed = True
        self._add(x)
    def close(self):
        if not self._open: return
        self._open = False
        if not self._changed: return
        out = self._data
        start = len(out)
        for x in self.filelist:
            name = x.filename.encode()
            _le(out, 0x02014B50, 4)
            out.append(u8(x.create_version))
            out.append(u8(x.create_system))
            _le(out, x.extract_version, 2)
            _header(out, x)
            _le(out, len(name), 2)
            _le(out, len(x.extra), 2)
            _le(out, len(x.comment), 2)
            _le(out, 0, 4)
            _le(out, x.external_attr, 4)
            _le(out, x.header_offset, 4)
            out.extend(name)
            out.extend(x.extra)
            out.extend(x.comment)
        size = len(out) - start
        _le(out, 0x06054B50, 4)
        _le(out, 0, 4)
        for v in [len(self.filelist), len(self.filelist)]: _le(out, v, 2)
        _le(out, size, 4)
        _le(out, start, 4)
        _le(out, len(self.comment), 2)
        out.extend(self.comment)
        f = self._file
        if f is None: _files.write_all(self.filename, out)
        else:
            f.seek(0)
            f.truncate()
            f.write(out)
    def __enter__(self) -> ZipFile: return self
    def __exit__(self): self.close()
    def __repr__(self) -> str: return f"<zipfile.ZipFile filename={self.filename!r} mode={self.mode!r}>" if self._open else "<zipfile.ZipFile [closed]>"

def _new_info(name) -> ZipInfo:
    if isinstance(name, ZipInfo): return name
    else:
        x = ZipInfo()
        x.filename = str(name)
        t = _time.localtime(_time.time())
        x.date_time = (t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec)
        x.external_attr = 0o40775 << 16 | 0x10 if x.is_dir() else 0o600 << 16
        return x
# The part that both headers of a member have
def _header(out: list[u8], x: ZipInfo):
    t = x.date_time
    _le(out, x.flag_bits, 2)
    _le(out, x.compress_type, 2)
    _le(out, t[3] << 11 | t[4] << 5 | t[5] // 2, 2)
    _le(out, t[0] - 1980 << 9 | t[1] << 5 | t[2], 2)
    _le(out, x.CRC, 4)
    _le(out, x.compress_size, 4)
    _le(out, x.file_size, 4)
def _read_zip64(x: ZipInfo):
    e = x.extra
    i = 0
    while i + 4 <= len(e):
        n = _u16(e, i + 2)
        if _u16(e, i) == 1:
            k = i + 4
            if x.file_size == 0xFFFFFFFF:
                x.file_size = _u64(e, k)
                k += 8
            if x.compress_size == 0xFFFFFFFF:
                x.compress_size = _u64(e, k)
                k += 8
            if x.header_offset == 0xFFFFFFFF: x.header_offset = _u64(e, k)
        i += 4 + n
def _clean(name: str) -> str:
    # characters that Windows does not allow in names
    return "".join(["_" if c in ":<>|\"?*" else c for c in name]).rstrip(". ") if _os.name == "nt" else name

# A member that is read or written like a file
class ZipExtFile(_io.BytesIO):
    name: str = ""
    _zip: ZipFile? = None
    def __init__(self, name: str, z: ZipFile?):
        super().__init__()
        self.name = name
        self._zip = z
    def close(self):
        z = self._zip
        if z is not None and not self.closed: z.writestr(self.name, self._data)
        self.closed = True

def _cp437() -> list[str]:
    high = "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\xa0"
    return [chr(i) for i in range(128)] + list(high)
_CP437 = _cp437()
