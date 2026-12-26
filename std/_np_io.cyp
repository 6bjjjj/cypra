# Files of numpy.cyp: save() and load() in numpy's own formats .npy and .npz, text files, raw bytes.
#
# The type of an array is known at compile time, so load() has to know it, too. It takes the type from, in this order: an annotation,
#     a: np.ndarray[float, (int, int)] = np.load("a.npy")
# a call np.save("a.npy", x) with the same literal name earlier in the program, or the file itself, when it exists while the program is
# compiled. The same holds for data["x"] of an .npz file and np.savez(..., x=...). A file with another type than that is an error at run
# time; whole numbers are read as floats and small types as larger ones.

from _np_core import *
from _np_kernel import *
import _files, zipfile as _zip, io as _io

# ---------------------------------------------------------------- bytes of elements

# n elements from the bytes behind position p
def from_bytes(z, b: list[u8], p: int, n: int):
    size = item_size(z)
    if p + n * size > len(b): raise ValueError(f"cannot reshape array of size {(len(b) - p) // size} into shape ({n},)")
    if isinstance(z, complex128):
        v = _numbers_at(0.0, b, p, 2 * n)
        return [complex128(v[2 * i], v[2 * i + 1]) for i in range(n)]
    else: return _numbers_at(z, b, p, n)
def _numbers_at[T](z: T, b: list[u8], p: int, n: int) -> list[T]:
    out = [T(0)] * n
    part = b[p:p + n * item_size(z)] if p > 0 or n * item_size(z) != len(b) else b
    if n > 0: memcpy(out, part, n * item_size(z))
    return out
def frombuffer(buffer: list[u8], dtype: Literal = float, count: int = -1, offset: int = 0):
    z = zero_by(dtype)
    size = item_size(z)
    if count < 0 and (len(buffer) - offset) % size != 0: raise ValueError("buffer size must be a multiple of element size")
    n = count if count >= 0 else (len(buffer) - offset) // size
    if offset + n * size > len(buffer): raise ValueError("buffer is smaller than requested size")
    return fresh(from_bytes(z, buffer, offset, n), (n,))
def fromfile(file, dtype: Literal = float, count: int = -1, sep: str = "", offset: int = 0):
    if sep: return fromstring(_files.read_all(file).decode(), dtype, count, sep)
    b = _files.read_all(file)
    n = (len(b) - offset) // item_size(zero_by(dtype))
    return frombuffer(b[offset:offset + n * item_size(zero_by(dtype))], dtype, min(count, n) if count >= 0 else n)
# Numbers from a text
def fromstring(string: str, dtype: Literal = float, count: int = -1, sep: str = " "):
    z = zero_by(dtype)
    parts = string.split() if not sep.strip() else [s.strip() for s in string.split(sep.strip())]
    if parts and not parts[-1]: parts.pop()
    if count >= 0: parts = parts[:count]
    return fresh([_parsed(z, s, 0, i) for i, s in enumerate(parts)], (len(parts),))
def fromiter(iter, dtype: Literal, count: int = -1):
    z = zero_by(dtype)
    out = new(0, z)
    if count != 0:
        for x in iter:
            out.append(cast(z, x))
            if len(out) == count: break
    return fresh(out, (len(out),))

# ---------------------------------------------------------------- .npy

def npy(a) -> list[u8]:
    # the content of a .npy file, byte for byte what numpy writes
    s = ints(a.shape)
    shape = "(" + ", ".join([str(n) for n in s]) + (",)" if len(s) == 1 else ")")
    head = f"{{'descr': '{type_code(zero_of(a._d))}', 'fortran_order': False, 'shape': {shape}, }}"
    # room for growth, then up to a multiple of 64
    if s: head += " " * (21 - len(str(s[0])))
    n = len(head) + 1
    head += " " * (64 - (10 + n) % 64) + "\n"
    out: list[u8] = b"\x93NUMPY\x01\x00"
    out.append(u8(len(head) & 255))
    out.append(u8(len(head) >> 8))
    out.extend(head.encode())
    out.extend(to_bytes(a))
    return out
struct Header:
    code: str
    fortran: bool
    shape: list[int]
    start: int              # of the data
def read_header(b: list[u8]) -> Header:
    if len(b) < 10 or b[0] != 0x93 or b[1:6] != b"NUMPY": raise ValueError("the file is not a .npy file")
    n = int(b[8]) | int(b[9]) << 8
    start = 10
    if b[6] >= 2:
        n |= int(b[10]) << 16 | int(b[11]) << 24
        start = 12
    text = b[start:start + n].decode()
    code = _between(text, "'descr': '", "'")
    if not code: raise ValueError("np.load() does not read arrays of records or objects")
    dims = [int(x) for x in _between(text, "'shape': (", ")").split(",") if x.strip()]
    return Header(code, "'fortran_order': True" in text, dims, start + n)
def _between(s: str, a: str, b: str) -> str:
    i = s.find(a)
    if i < 0: return ""
    i += len(a)
    k = s.find(b, i)
    return s[i:k]
# The array in a .npy file as one with the element type of z and as many dimensions as `proto`
def _array_from(b: list[u8], z, proto):
    h = read_header(b)
    if len(h.shape) != len(proto) or not _readable(h.code, type_code(z)):
        raise TypeError(f"the file holds an array of {len(h.shape)} dimension{'s' if len(h.shape) != 1 else ''} and dtype {h.code}, but the program was compiled for {len(proto)} and {type_code(z)}: annotate the variable that takes the result of np.load()")
    n = 1
    for k in h.shape: n *= k
    v = _elements(h.code, z, b, h.start, n)
    if not h.fortran: return fresh(v, _tuple_like(h.shape, proto, 0))
    return fresh(v, _tuple_like(h.shape[::-1], proto, 0)).T
def _tuple_like(xs: list[int], proto, k: int):
    if isinstance(proto, ((),)): return ()
    else: return (xs[k],) + _tuple_like(xs, proto[1:], k + 1)
def _readable(have: str, want: str) -> bool:
    if have[1:] == want[1:]: return True
    a, b, n, m = have[1], want[1], int(have[2:]), int(want[2:])
    if a == "b": return b != "b"
    if b == "f": return a in "iu" or a == "f" and n <= m
    if b == "c": return a in "iuf"
    return a == b and n <= m or a == "u" and b == "i" and n < m
def _elements(code: str, z, b: list[u8], p: int, n: int):
    c = code[1:]
    if code[0] == ">": raise ValueError("np.load() does not read big-endian files")
    if c == type_code(z)[1:]: return from_bytes(z, b, p, n)
    if c == "f8": return [cast(z, x) for x in from_bytes(0.0, b, p, n)]
    if c == "f4": return [cast(z, x) for x in from_bytes(f32(0), b, p, n)]
    if c == "i8": return [cast(z, x) for x in from_bytes(0, b, p, n)]
    if c == "i4": return [cast(z, x) for x in from_bytes(i32(0), b, p, n)]
    if c == "i2": return [cast(z, x) for x in from_bytes(i16(0), b, p, n)]
    if c == "i1": return [cast(z, x) for x in from_bytes(i8(0), b, p, n)]
    if c == "u4": return [cast(z, x) for x in from_bytes(u32(0), b, p, n)]
    if c == "u2": return [cast(z, x) for x in from_bytes(u16(0), b, p, n)]
    if c == "u1" or c == "b1": return [cast(z, x) for x in from_bytes(u8(0), b, p, n)]
    raise ValueError(f"np.load() does not read arrays of type {code}")

# Writes an array to a file (".npy" is added when it is missing) or to an io.BytesIO
def save(file: Literal, arr, allow_pickle: bool = True):
    a = asarray(arr)
    if __known(file): __note("npy:" + (file if file.endswith(".npy") else file + ".npy"), a)
    if isinstance(file, str): _files.write_all(file if file.endswith(".npy") else file + ".npy", npy(a))
    elif isinstance(file, _io.BytesIO): file.write(npy(a))
    else:
        path = str(file)
        _files.write_all(path if path.endswith(".npy") else path + ".npy", npy(a))
def load(file: Literal, mmap_mode: str? = None, allow_pickle: bool = False, expected: Expected = None):
    if __known(file) and file.endswith(".npz"):
        if __npz(file): return NpzFile(file)            # and the types of the arrays are known, if it exists now
        else: return NpzFile(file)
    elif expected is not None: return _load_as(file, expected)
    elif not __known(file): __error("the type of the array has to be known: write a: np.ndarray[float, (int, int)] = np.load(...), or load the file by a literal name (an .npz file: np.lib.npyio.NpzFile(name))")
    elif __noted("npy:" + file) != "": return _load_noted(file, __noted("npy:" + file))
    elif __npy(file) != "": return _load_noted(file, __npy(file))
    else: __error("the type of the array has to be known: write a: np.ndarray[float, (int, int)] = np.load(...); there is no file with this name now that could tell it")
def _load_noted(file, code: Literal): return _array_from(_content(file), zero_by(code[:code.find(":")]), _proto(int(code[code.find(":") + 1:])))
def _proto(n: Literal):
    if n == 0: return ()
    else: return (0,) + _proto(n - 1)
def _content(file) -> list[u8]:
    if isinstance(file, _io.BytesIO): return file.read()
    else: return _files.read_all(file)
def _load_as[T, S](file, kind: _Type[ndarray[T, S]]) -> ndarray[T, S]:
    none: list[T] = []
    shapes: list[S] = []
    return _array_from(_content(file), zero_of(none), _zeros_of(shapes))
# A shape of zeros from a list that only shows the type
def _zeros_of(shapes):
    if isinstance(shapes, list[(int,)]): return (0,)
    elif isinstance(shapes, list[(int, int)]): return (0, 0)
    elif isinstance(shapes, list[(int, int, int)]): return (0, 0, 0)
    elif isinstance(shapes, list[(int, int, int, int)]): return (0, 0, 0, 0)
    elif isinstance(shapes, list[(int, int, int, int, int)]): return (0, 0, 0, 0, 0)
    else: return ()

# ---------------------------------------------------------------- .npz

# np.savez("a.npz", x, y, name=z): positional arrays are called arr_0, arr_1 and so on.
def savez(file, *args, **kwds):
    __notes("npz:", kwds)
    _save_all(file, 0, _positional(*args) + __pairs(kwds))
def savez_compressed(file, *args, **kwds):
    __notes("npz:", kwds)
    _save_all(file, 8, _positional(*args) + __pairs(kwds))
def _positional(*args):
    _count(*args)
    return _named(0, args)
def _count(*xs) -> int: return len(xs)
def _named(k: Literal, xs):
    if isinstance(xs, ((),)): return ()
    else:
        __note("npz:arr_" + str(k), asarray(xs[0]))
        return ((f"arr_{k}", xs[0]),) + _named(k + 1, xs[1:])
def _save_all(file, method: int, pairs):
    z = _zip_for(file, method)
    _write_members(z, pairs)
    z.close()
def _zip_for(file, method: int) -> _zip.ZipFile:
    if isinstance(file, _io.BytesIO): return _zip.ZipFile(file, "w", method)
    else:
        name = str(file)
        return _zip.ZipFile(name if name.endswith(".npz") else name + ".npz", "w", method)
def _write_members(z: _zip.ZipFile, pairs):
    if isinstance(pairs, ((),)): return
    else:
        z.writestr(_zip.ZipInfo(pairs[0][0] + ".npy"), npy(asarray(pairs[0][1])), z.compression)
        _write_members(z, pairs[1:])
# The arrays of an .npz file by name
class NpzFile:
    zip: _zip.ZipFile
    def __init__(self, file): self.zip = _zip.ZipFile(file)
    @property
    def files(self) -> list[str]: return [n.removesuffix(".npy") for n in self.zip.namelist()]
    def __contains__(self, name: str) -> bool: return name in self.files
    def __iter__(self) -> Iterator[str]:
        for n in self.files: yield n
    def __len__(self) -> int: return len(self.files)
    def keys(self) -> list[str]: return self.files
    def _member(self, name: str) -> list[u8]:
        if name not in self.files: raise KeyError(f"{name} is not a file in the archive")
        return self.zip.read(name + ".npy")
    def __getitem__(self, name: Literal, expected: Expected = None):
        if expected is not None: return _member_as(self._member(name), expected)
        elif not __known(name): __error("the type of the array has to be known: use a literal name, or annotate the variable that takes data[name]")
        elif __noted("npz:" + name) != "": return _array_from(self._member(name), zero_by(__noted("npz:" + name)[:__noted("npz:" + name).find(":")]), _proto(int(__noted("npz:" + name)[__noted("npz:" + name).find(":") + 1:])))
        else: __error("the type of this array is not known: write a: np.ndarray[float, (int, int)] = data[...]")
    def close(self): self.zip.close()
    def __enter__(self) -> NpzFile: return self
    def __exit__(self): self.close()
def _member_as[T, S](b: list[u8], kind: _Type[ndarray[T, S]]) -> ndarray[T, S]:
    none: list[T] = []
    shapes: list[S] = []
    return _array_from(b, zero_of(none), _zeros_of(shapes))

# ---------------------------------------------------------------- text

# Like loadtxt, but fields that are empty or no numbers become `filling_values`, nan if nothing else is said
def genfromtxt(fname, dtype: Literal = float, comments: str? = "#", delimiter: str? = None, skip_header: int = 0, skip_footer: int = 0, usecols: Items = None, filling_values: float? = None,
               names: bool? = None, unpack: bool = False, max_rows: int? = None, encoding: str? = None):
    z = zero_by(dtype)
    if names is not None: raise ValueError("genfromtxt() makes no arrays with named columns: use skip_header=1")
    rows: list[list[str]] = []
    lines = _lines_of(fname)[skip_header:]
    for line in lines:
        text = line.partition(comments)[0] if comments else line
        if not text.strip(): continue
        rows.append([s.strip() for s in (text.strip().split() if delimiter is None else text.strip("\r\n").split(delimiter))])
    if skip_footer > 0: rows = rows[:-skip_footer]
    if max_rows is not None: rows = rows[:max_rows]
    width = len(rows[0]) if rows else 0
    for i, r in enumerate(rows):
        if len(r) != width: raise ValueError(f"Some errors were detected !\n    Line #{i + 1 + skip_header} (got {len(r)} columns instead of {width})")
    keep = _columns(usecols) ?? list(range(width))
    missing = filling_values ?? NAN
    out = new(0, z)
    for r in rows:
        for k in keep:
            v = missing
            try: v = float(r[k])
            except ValueError: pass
            out.append(cast(z, v) if v == v or isinstance(z, (float, f32)) else cast(z, -1))
    a = fresh(out, (len(rows), len(keep)))
    return a.T if unpack else a

# A matrix from a text file, from an open file or from a list of lines. It always has two dimensions, also when the file has only one
# column: use .ravel() for a line. unpack=True exchanges rows and columns.
def loadtxt(fname, dtype: Literal = float, comments: str? = "#", delimiter: str? = None, converters=None, skiprows: int = 0, usecols: Items = None, unpack: bool = False, ndmin: int = 0,
            encoding: str? = None, max_rows: int? = None):
    z = zero_by(dtype)
    if converters is not None: __error("loadtxt() has no converters: read the lines with csv.reader or str.split")
    else:
        if ndmin == 1: raise ValueError("loadtxt() gives a matrix: use .ravel() to get a line")
        return _loaded(_lines_of(fname), z, comments ?? "", delimiter, skiprows, _columns(usecols), unpack, max_rows)
def _columns(c=None) -> list[int]?:
    if c is None: return None
    elif isinstance(c, int): return [c]
    else: return [int(k) for k in c]
def _lines_of(source) -> list[str]:
    if isinstance(source, str):
        with open(source) as f: return f.read().split("\n")
    elif isinstance(source, list[str]): return source
    else: return [line for line in source]
def _loaded(lines: list[str], z, comments: str, delimiter: str?, skiprows: int, usecols: list[int]?, unpack: bool, max_rows: int?):
    out = new(0, z)
    width = -1
    rows = 0
    if True:
        for i, line in enumerate(lines):
            if i < skiprows: continue
            if max_rows is not None and rows >= max_rows: break
            text = (line.partition(comments)[0] if comments else line).strip()
            if not text: continue
            parts = text.split(delimiter)
            if width >= 0 and len(parts) != width: raise ValueError(f"the number of columns changed from {width} to {len(parts)} at row {rows + 1}; use `usecols` to select a subset and avoid this error")
            width = len(parts)
            for k in usecols ?? list(range(width)): out.append(_parsed(z, parts[k].strip(), rows, k))
            rows += 1
    r = fresh(out, (rows, max(width, 0) if usecols is None else len(usecols)))
    return r.T if unpack else r
def _parsed(z, s: str, row: int, column: int):
    try:
        if isinstance(z, (float, f32, complex128)): return cast(z, float(s))
        else: return cast(z, int(s))
    except ValueError: raise ValueError(f"could not convert string '{s}' to {dtype_name(z)} at row {row}, column {column + 1}.")
def savetxt(fname, X, fmt="%.18e", delimiter: str = " ", newline: str = "\n", header: str = "", footer: str = "", comments: str = "# ", encoding: str? = None):
    # fmt: one format for every number, one for X whole row ("%d: %.2f"), or X list with one per column
    x = asarray(X)
    s = x.shape
    if isinstance(s, tuple[int]): savetxt(fname, x.reshape((s[0], 1)), fmt, delimiter, newline, header, footer, comments)
    else:
        n, w = x.shape
        form = [_Percent("", "s", "")][:0]
        if isinstance(fmt, str):
            form = _percents(fmt)
            if len(form) == 1:
                for _ in range(1, w): form.append(form[0])
            elif len(form) != w: raise ValueError(f"fmt has wrong number of % formats:  {fmt}")
            else: delimiter = ""
        else:
            for t in fmt: form.extend(_percents(t))
            if len(form) != w: raise ValueError(f"fmt has wrong shape.  {fmt}")
        v = flat_copy(x)
        text = comments + header.replace("\n", "\n" + comments) + newline if header else ""
        text += "".join([delimiter.join([form[j].before + _formatted(v[i * w + j], form[j].spec) + form[j].after for j in range(w)]) + newline for i in range(n)])
        if footer: text += comments + footer.replace("\n", "\n" + comments) + newline
        if isinstance(fname, str):
            with open(fname, "w") as f: f.write(text)
        else: fname.write(text)
# "a %5.2f b" as the text before, the format of an f-string and the text after
struct _Percent:
    before: str
    spec: str
    after: str
def _percents(fmt: str) -> list[_Percent]:
    out: list[_Percent] = []
    text = ""
    i = 0
    while i < len(fmt):
        if fmt[i] != "%": text += fmt[i]
        elif fmt[i:i + 2] == "%%":
            text += "%"
            i += 1
        else:
            k = i + 1
            flags = ""
            while k < len(fmt) and fmt[k] in "-+ 0#":
                flags += fmt[k]
                k += 1
            size = ""
            while k < len(fmt) and fmt[k] in "0123456789.":
                size += fmt[k]
                k += 1
            if k >= len(fmt) or not (fmt[k] in "diouxXeEfFgGs"): raise ValueError(f"invalid fmt: {fmt!r}")
            kind = "d" if fmt[k] in "iu" else fmt[k]
            sign = "+" if "+" in flags else " " if " " in flags else ""
            side = "<" if "-" in flags else ">" if kind == "s" else ""
            zero = "0" if "0" in flags and side == "" else ""
            out.append(_Percent(text, side + sign + ("#" if "#" in flags else "") + zero + size + kind, ""))
            text = ""
            i = k
        i += 1
    if not out: raise ValueError(f"fmt has wrong number of % formats:  {fmt}")
    out[-1].after = text
    return out
def _formatted(x, spec: str) -> str:
    if spec[-1] == "s": return f"{str(x):{spec}}"
    if spec[-1] in "doxX": return f"{int(x):{spec}}"
    return f"{float(x):{spec}}"
