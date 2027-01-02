# Numbers to bytes and back, for binary files and network protocols, like Python's struct.
#
#     import struct
#     head = struct.pack("<IhB", 1, -2, 3)
#     n, x, flag = struct.unpack("<IhB", head)
#     width, height = struct.unpack_from(">II", png, 16)
#     for x, y in struct.iter_unpack("<ff", data): print(x, y)
#     point = struct.Struct("<2d");  point.size;  point.pack(1.5, 2);  x, y = point.unpack(data)
#
# All codes of Python: x c b B ? h H i I l L q Q n N e f d s p P, counts, and the orders @ = < > !.
# The format of the functions that unpack has to be a literal text in the call: it decides the types of the results. Bytes come as
# list[u8]. A Q that does not fit in an int (2 ** 63 and more) raises OverflowError.

import bits as _bits

class error(Exception): pass

extern def cys_platform() -> str threadsafe
_LONG = 4 if cys_platform() == "windows" else 8

# The size of a code; `native` sizes are those of the C compiler
def _size(c: str, native: bool) -> int:
    if c in "xcbB?sp": return 1
    if c in "hHe": return 2
    if c in "iIf": return 4
    if c in "lL": return _LONG if native else 4
    if c in "qQd": return 8
    if c in "nNP" and native: return 8
    raise error("bad char in struct format")

struct _Field:
    code: str
    count: int              # how many values, or how many bytes for s and p
    at: int                 # offset of the first one
class _Layout:
    fields: list[_Field] = []
    size: int = 0
    big: bool = False
    native: bool = True
    values: int = 0
def _layout(format: str) -> _Layout:
    r = _Layout()
    f = format
    native = True
    align = True
    if f and f[0] in "@=<>!":
        native = align = f[0] == "@"
        r.big = f[0] in ">!"
        r.native = native
        f = f[1:]
    i = 0
    at = 0
    while i < len(f):
        if f[i].isspace():
            i += 1
            continue
        n = 1
        if f[i].isdigit():
            k = i
            while k < len(f) and f[k].isdigit(): k += 1
            if k == len(f): raise error("repeat count given without format specifier")
            n = int(f[i:k])
            i = k
        c = f[i]
        if ord(c) > 127: raise UnicodeEncodeError(f"'ascii' codec can't encode character {ascii(c)} in position {i + len(format) - len(f)}: ordinal not in range(128)")
        size = _size(c, native)
        if align and size > 1: at = (at + size - 1) // size * size
        if c != "x": r.fields.append(_Field(c, n, at))
        if c != "x": r.values += 1 if c in "sp" else n
        at += size * n
        i += 1
    r.size = at
    return r
def calcsize(format: str) -> int: return _layout(format).size

# ---------------------------------------------------------------- packing

# A value to pack in a form that does not depend on its type
struct _Value:
    whole: int
    real: float
    text: list[u8]
    kind: str               # "int", "float", "bytes" or "bool"
def _value(x) -> _Value:
    if isinstance(x, bool): return _Value(1 if x else 0, 1.0 if x else 0.0, [], "bool")
    elif isinstance(x, (float, f32)): return _Value(0, float(x), [], "float")
    elif isinstance(x, u64): return _Value(int(x) if x < u64(1) << 63 else int(x - (u64(1) << 63)) -% 9223372036854775807 -% 1, 0.0, [], "u64")
    elif isinstance(x, (int, i8, i16, i32, u8, u16, u32)): return _Value(int(x), float(int(x)), [], "int")
    elif isinstance(x, list[u8]): return _Value(0, 0.0, x, "bytes")
    elif isinstance(x, str): raise error("required argument is not an integer: a str has to be encoded first")
    else: return _Value(x, 0.0, [], "int")
def _values(xs) -> list[_Value]:
    if isinstance(xs, vartuple): return [_value(x) for x in xs]
    elif isinstance(xs, ((),)): return []
    elif isinstance(xs, tuple): return [_value(xs[0])] + _values(xs[1:])
    else: return [_value(x) for x in xs]
def pack(format: str, *v) -> list[u8]: return _pack(_layout(format), _values(v))
def pack_into(format: str, buffer: list[u8], offset: int, *v):
    l = _layout(format)
    data = _pack(l, _values(v))
    at = offset + len(buffer) if offset < 0 else offset
    if at < 0 or at + len(data) > len(buffer): raise error(f"pack_into requires a buffer of at least {at + len(data)} bytes for packing {len(data)} bytes at offset {at} (actual buffer size is {len(buffer)})")
    for i in range(len(data)): buffer[at + i] = data[i]
def _pack(l: _Layout, v: list[_Value]) -> list[u8]:
    if len(v) != l.values: raise error(f"pack expected {l.values} items for packing (got {len(v)})")
    out = bytes(l.size)
    k = 0
    for f in l.fields:
        if f.code == "s" or f.code == "p":
            x = v[k]
            if x.kind != "bytes": raise error(f"argument for '{f.code}' must be a bytes object")
            data = x.text
            if f.code == "p":
                n = min(len(data), f.count - 1, 255)
                if f.count > 0: out[f.at] = u8(max(n, 0))
                for i in range(n): out[f.at + 1 + i] = data[i]
            else:
                for i in range(min(len(data), f.count)): out[f.at + i] = data[i]
            k += 1
            continue
        size = _size(f.code, l.native)
        for j in range(f.count):
            _put(out, f.at + j * size, f.code, size, l.big, l.native, v[k])
            k += 1
    return out
def _put(out: list[u8], at: int, c: str, size: int, big: bool, native: bool, v: _Value):
    x = v.whole
    if c == "c":
        if v.kind != "bytes" or len(v.text) != 1: raise error("char format requires a bytes object of length 1")
        x = int(v.text[0])
    elif c in "efd":
        if v.kind == "bytes": raise error("required argument is not a float")
        if c == "d": x = _bits.f64_bits(v.real)
        elif c == "f":
            # (in the format of the computer it becomes infinite, as in C)
            if not native and abs(v.real) > 3.4028235677973366e+38 and v.real - v.real == 0.0: raise OverflowError("float too large to pack with f format")
            x = int(_bits.f32_bits(_narrow(v.real)))
        else: x = _half(v.real)
    elif c == "?": x = 1 if v.whole != 0 or v.real != 0.0 else 0
    else:
        if v.kind == "float" or v.kind == "bytes": raise error("required argument is not an integer")
        signed = c in "bhilqn"
        if size < 8 or not signed and v.kind != "u64" and x < 0:
            low = -(1 << size * 8 - 1) if signed else 0
            high = (1 << size * 8 - (1 if signed else 0)) - 1 if size < 8 else 9223372036854775807
            if x < low or x > high:
                raise error(f"'{c}' format requires {low} <= number <= {high if size < 8 else '18446744073709551615'}")
    for i in range(size): out[at + (size - 1 - i if big else i)] = u8(x >> 8 * i & 255)
def _narrow(x: float) -> f32: return f32(x) if x - x == 0.0 else _bits.f32_from(u32(0x7F800000 if x > 0.0 else 0xFF800000 if x < 0.0 else 0x7FC00000))
def _half(x: float) -> int:
    # half precision, rounded to even
    b = _bits.f64_bits(x)
    sign = 0x8000 if b < 0 else 0
    a = abs(x)
    if x != x: return sign | 0x7E00
    if a >= 65520.0:
        if a - a == 0.0: raise OverflowError("float too large to pack with e format")
        return sign | 0x7C00
    if a < 6.103515625e-05: return sign | round(a * 16777216.0)
    e = 0
    m = a
    while m >= 2.0:
        m /= 2.0
        e += 1
    while m < 1.0:
        m *= 2.0
        e -= 1
    return sign | ((e + 15 << 10) + round((m - 1.0) * 1024.0))

# ---------------------------------------------------------------- unpacking

# The results are built field by field while the program is compiled: one call of these templates for every code of the format.
# `at` counts from the start `o` of the data, so that native alignment can be calculated.
def _fields(f: Literal, b: list[u8], o: int, at: int, big: Literal, native: Literal):
    if f == "": return ()
    elif f[0] == " ": return _fields(f[1:], b, o, at, big, native)
    else: return _counted(f, 0, "", b, o, at, big, native)
def _counted(f: Literal, n: Literal, digits: Literal, b: list[u8], o: int, at: int, big: Literal, native: Literal):
    if f == "": __error("the format ends with a count: a code has to follow")
    elif f[0] in "0123456789": return _counted(f[1:], n * 10 + int(f[0]), "yes", b, o, at, big, native)
    elif f[0] == "x": return _fields(f[1:], b, o, at + (n if digits == "yes" else 1), big, native)
    elif f[0] == "s": return (b[o + at:o + at + (n if digits == "yes" else 1)],) + _fields(f[1:], b, o, at + (n if digits == "yes" else 1), big, native)
    elif f[0] == "p": return (b[o + at + 1:o + at + 1 + min(int(b[o + at]), (n if digits == "yes" else 1) - 1)],) + _fields(f[1:], b, o, at + (n if digits == "yes" else 1), big, native)
    elif f[0] not in "cbB?hHiIlLqQnNPefd": __error("this format has a code that struct does not know")
    elif f[0] in "nNP" and not native: __error("the codes n, N and P need native sizes: no order, or @")
    elif digits == "yes": return _several(f[0], n, f[1:], b, o, _aligned(f[0], at, native), big, native)
    else: return _several(f[0], 1, f[1:], b, o, _aligned(f[0], at, native), big, native)
def _aligned(c: str, at: int, native: bool) -> int:
    if not native: return at
    n = _size(c, True)
    return (at + n - 1) // n * n
def _several(c: Literal, n: Literal, rest: Literal, b: list[u8], o: int, at: int, big: Literal, native: Literal):
    if n == 0: return _fields(rest, b, o, at, big, native)
    else: return (_one(c, b, o + at, big, native),) + _several(c, n - 1, rest, b, o, at + _size(c, native), big, native)
def _one(c: Literal, b: list[u8], i: int, big: Literal, native: Literal):
    if c == "c": return b[i:i + 1]
    elif c == "?": return b[i] != 0
    elif c == "B": return int(b[i])
    elif c == "b": return int(b[i]) - (256 if b[i] > 127 else 0)
    elif c == "e": return float(_bits.f16_from(u16(_unsigned(b, i, 2, big))))
    elif c == "f": return float(_bits.f32_from(u32(_unsigned(b, i, 4, big))))
    elif c == "d": return _bits.f64_from(_unsigned(b, i, 8, big))
    elif c in "hiln":
        w = _size(c, native) * 8
        x = _unsigned(b, i, w // 8, big)
        return x if w == 64 or x < 1 << w - 1 else x - (1 << w)
    elif c == "q": return _unsigned(b, i, 8, big)
    else:
        x = _unsigned(b, i, _size(c, native), big)
        if x < 0: raise OverflowError("an unsigned number of 64 bits that does not fit in an int")
        return x
# `n` bytes as a number; eight of them fill all bits of an int, so it may be negative
def _unsigned(b: list[u8], i: int, n: int, big: bool) -> int:
    x = 0
    if big:
        for k in range(n): x = x *% 256 +% int(b[i + k])
    else:
        for k in range(n - 1, -1, -1): x = x *% 256 +% int(b[i + k])
    return x

def unpack(format: Literal, buffer: list[u8]):
    if not __known(format): __error("write the format of struct.unpack() as a literal text in the call: it decides the types of the results")
    else:
        n = calcsize(format)
        if len(buffer) != n: raise error(f"unpack requires a buffer of {n} bytes")
        return _parts(format, buffer, 0)
def _parts(f: Literal, b: list[u8], o: int):
    if f == "": return ()
    elif f[0] == "<" or f[0] == "=": return _fields(f[1:], b, o, 0, False, False)
    elif f[0] == ">" or f[0] == "!": return _fields(f[1:], b, o, 0, True, False)
    elif f[0] == "@": return _fields(f[1:], b, o, 0, False, True)
    else: return _fields(f, b, o, 0, False, True)
def unpack_from(format: Literal, buffer: list[u8], offset: int = 0):
    if not __known(format): __error("write the format of struct.unpack_from() as a literal text in the call: it decides the types of the results")
    else:
        n = calcsize(format)
        at = offset + len(buffer) if offset < 0 else offset
        if at < 0: raise error(f"offset {offset} out of range for {len(buffer)}-byte buffer")
        if at + n > len(buffer): raise error(f"unpack_from requires a buffer of at least {at + n} bytes for unpacking {n} bytes at offset {at} (actual buffer size is {len(buffer)})")
        return _parts(format, buffer, at)
def iter_unpack(format: Literal, buffer: list[u8]):
    if not __known(format): __error("write the format of struct.iter_unpack() as a literal text in the call: it decides the types of the results")
    else:
        n = calcsize(format)
        if n == 0: raise error("cannot iteratively unpack with a struct of length 0")
        if len(buffer) % n != 0: raise error(f"iterative unpacking requires a buffer of a multiple of {n} bytes")
        return (_parts(format, buffer, i) for i in range(0, len(buffer), n))

# A format that is used often: struct.Struct("<2d")
def Struct(format: Literal):
    if not __known(format): __error("write the format of struct.Struct() as a literal text in the call: it decides the types of the results")
    else: return Packer(format, calcsize(format), lambda b, o: _parts(format, b, o))
class Packer[T]:
    format: str
    size: int
    _read: fn(list[u8], int) -> T
    def pack(self, *v) -> list[u8]: return _pack(_layout(self.format), _values(v))
    def pack_into(self, buffer: list[u8], offset: int, *v): pack_into(self.format, buffer, offset, *v)
    def unpack(self, buffer: list[u8]) -> T:
        if len(buffer) != self.size: raise error(f"unpack requires a buffer of {self.size} bytes")
        read = self._read
        return read(buffer, 0)
    def unpack_from(self, buffer: list[u8], offset: int = 0) -> T:
        at = offset + len(buffer) if offset < 0 else offset
        if at < 0 or at + self.size > len(buffer): raise error(f"unpack_from requires a buffer of at least {at + self.size} bytes for unpacking {self.size} bytes at offset {at} (actual buffer size is {len(buffer)})")
        read = self._read
        return read(buffer, at)
    def iter_unpack(self, buffer: list[u8]) -> Iterator[T]:
        if self.size == 0 or len(buffer) % self.size != 0: raise error(f"iterative unpacking requires a buffer of a multiple of {self.size} bytes")
        return self._all(buffer)            # (the error comes at once, not with the first element)
    def _all(self, buffer: list[u8]) -> Iterator[T]:
        for i in range(0, len(buffer), self.size): yield self.unpack_from(buffer, i)
