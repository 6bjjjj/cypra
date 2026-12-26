# GGUF, the file format of models for llama.cpp and Ollama: reads the description of a model and its tensors.
#
#     from llm.gguf import open_gguf, find_model
#     g = open_gguf(find_model("gemma3:270m"))            # reads the header only
#     print(g.meta.get_str("general.architecture"), g.meta.get_int("gemma3.block_count"))
#     t = g.tensors["blk.0.attn_norm.weight"]
#     print(t.shape, kind_name(t.kind), g.floats(t)[:4])
#
# Versions 2 and 3, little endian. Every length and position in the file is checked against its size: a damaged file raises ValueError.
# A File of Cypra has no seek, so read() goes forward through the file and starts again from the beginning for a tensor that lies further
# in front. Reading the tensors in the order of g.tensors (the order of the file) costs nothing extra.

import bits, json, os

# ---------------------------------------------------------------- metadata

# Types of metadata values
_U8, _I8, _U16, _I16, _U32, _I32, _F32, _BOOL, _STR, _ARR, _U64, _I64, _F64 = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12
_NAMES = ["u8", "i8", "u16", "i16", "u32", "i32", "f32", "bool", "str", "list", "u64", "i64", "f64"]
_WIDTH = [1, 1, 2, 2, 4, 4, 4, 1, 0, 0, 8, 8, 8]        # 0: no fixed size
_MAX_HEAD = 1 << 30
_MAX_DEPTH = 8

struct _Value:
    kind: int       # for a list the type of its elements
    at: int         # where the value, or the first element, starts in the header
    n: int          # number of elements, -1 for a single value

# The texts of a list without making a str of each: text k is data[at[k]:end[k]].
class Texts:
    data: list[u8]
    at: list[int]
    end: list[int]
    def __len__(self) -> int: return len(self.at)
    def __getitem__(self, k: int) -> str: return self.data[self.at[k]:self.end[k]].decode()
    def __repr__(self) -> str: return f"Texts({len(self.at)})"

# The key/value pairs of the header. The get functions raise KeyError for a missing key unless there is a default, and ValueError for a
# value of another type.
class Meta:
    _b: list[u8]
    _d: dict[str, _Value]
    def __len__(self) -> int: return len(self._d)
    def __contains__(self, key: str) -> bool: return key in self._d
    def __iter__(self) -> Iterator[str]:
        for k in self._d: yield k
    def keys(self) -> list[str]: return self._d.keys()
    def __repr__(self) -> str: return f"Meta({self._d.keys()})"
    # "u32", "str", "list[f32]"..., or "" for a missing key
    def kind(self, key: str) -> str:
        v = self._d.get(key)
        if v is None: return ""
        return _NAMES[v.kind] if v.n < 0 else f"list[{_NAMES[v.kind]}]"
    # Number of elements of a list, 1 for a single value, 0 for a missing key
    def count(self, key: str) -> int:
        v = self._d.get(key)
        return 0 if v is None else 1 if v.n < 0 else v.n

    def get_int(self, key: str, default: int? = None) -> int:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if v.n >= 0 or not _is_int(v.kind): raise self._wrong(key, "an integer")
        return _int(self._b, v.kind, v.at)
    def get_float(self, key: str, default: float? = None) -> float:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if v.n >= 0 or not _is_number(v.kind): raise self._wrong(key, "a number")
        return _float(self._b, v.kind, v.at)
    def get_bool(self, key: str, default: bool? = None) -> bool:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if v.n >= 0 or not _is_int(v.kind): raise self._wrong(key, "a bool")
        return _int(self._b, v.kind, v.at) != 0
    def get_str(self, key: str, default: str? = None) -> str:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if v.n >= 0 or v.kind != _STR: raise self._wrong(key, "a text")
        return _text(self._b, v.at)
    # A single value counts as a list with one element (some models have one number for all layers, others one for each).
    def get_ints(self, key: str, default: list[int]? = None) -> list[int]:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if not _is_int(v.kind): raise self._wrong(key, "a list of integers")
        b, w, k = self._b, _WIDTH[v.kind], v.kind
        return [_int(b, k, v.at + i * w) for i in range(abs(v.n))]
    def get_floats(self, key: str, default: list[float]? = None) -> list[float]:
        v = self._d.get(key)
        if v is None: return _or(key, default)
        if not _is_number(v.kind): raise self._wrong(key, "a list of numbers")
        b, w, k = self._b, _WIDTH[v.kind], v.kind
        return [_float(b, k, v.at + i * w) for i in range(abs(v.n))]
    def get_strs(self, key: str, default: list[str]? = None) -> list[str]:
        if key not in self._d: return _or(key, default)
        t = self.texts(key)
        return [t[i] for i in range(len(t))]
    def texts(self, key: str) -> Texts:
        v = self._d.get(key)
        if v is None: raise KeyError(key)
        if v.kind != _STR: raise self._wrong(key, "a list of texts")
        n, b, p = abs(v.n), self._b, v.at
        at, end = [0] * n, [0] * n
        for i in range(n):
            at[i] = p + 8
            p += 8 + bits.int_at(b, p)
            end[i] = p
        return Texts(b, at, end)
    def _wrong(self, key: str, want: str) -> ValueError: return ValueError(f"GGUF metadata: {key} is {self.kind(key)}, not {want}")

def _or[T](key: str, default: T?) -> T:
    if default is None: raise KeyError(key)
    return default
def _is_int(k: int) -> bool: return k <= _I32 or k == _BOOL or k == _U64 or k == _I64
def _is_number(k: int) -> bool: return k != _STR and k != _ARR and k != _BOOL
def _text(b: list[u8], at: int) -> str: return b[at + 8:at + 8 + bits.int_at(b, at)].decode()
def _int(b: list[u8], kind: int, at: int) -> int:
    if kind == _U32: return int(bits.u32_at(b, at))
    if kind == _I32: return bits.i32_at(b, at)
    if kind == _U8 or kind == _BOOL: return int(b[at])
    if kind == _I8: return (int(b[at]) ^ 128) - 128
    if kind == _U16: return int(bits.u16_at(b, at))
    if kind == _I16: return (int(bits.u16_at(b, at)) ^ 0x8000) - 0x8000
    lo, hi = int(bits.u32_at(b, at)), bits.i32_at(b, at + 4)
    if kind == _U64 and hi < 0: raise ValueError("GGUF metadata: a number beyond 2**63 - 1")
    return hi * 0x100000000 + lo
def _float(b: list[u8], kind: int, at: int) -> float:
    if kind == _F32: return float(bits.f32_at(b, at))
    if kind == _F64: return bits.f64_at(b, at)
    return float(_int(b, kind, at))

# ---------------------------------------------------------------- tensors

struct _Kind:
    name: str
    block: int      # number of values stored together
    size: int       # bytes of such a block
_KINDS = {0: _Kind("F32", 1, 4), 1: _Kind("F16", 1, 2), 2: _Kind("Q4_0", 32, 18), 3: _Kind("Q4_1", 32, 20), 6: _Kind("Q5_0", 32, 22),
    7: _Kind("Q5_1", 32, 24), 8: _Kind("Q8_0", 32, 34), 9: _Kind("Q8_1", 32, 36), 10: _Kind("Q2_K", 256, 84), 11: _Kind("Q3_K", 256, 110),
    12: _Kind("Q4_K", 256, 144), 13: _Kind("Q5_K", 256, 176), 14: _Kind("Q6_K", 256, 210), 15: _Kind("Q8_K", 256, 292),
    16: _Kind("IQ2_XXS", 256, 66), 17: _Kind("IQ2_XS", 256, 74), 18: _Kind("IQ3_XXS", 256, 98), 19: _Kind("IQ1_S", 256, 50),
    20: _Kind("IQ4_NL", 32, 18), 21: _Kind("IQ3_S", 256, 110), 22: _Kind("IQ2_S", 256, 82), 23: _Kind("IQ4_XS", 256, 136),
    24: _Kind("I8", 1, 1), 25: _Kind("I16", 1, 2), 26: _Kind("I32", 1, 4), 27: _Kind("I64", 1, 8), 28: _Kind("F64", 1, 8),
    29: _Kind("IQ1_M", 256, 56), 30: _Kind("BF16", 1, 2), 34: _Kind("TQ1_0", 256, 54), 35: _Kind("TQ2_0", 256, 66),
    39: _Kind("MXFP4", 32, 17), 40: _Kind("NVFP4", 64, 36), 41: _Kind("Q1_0", 128, 18), 42: _Kind("Q2_0", 64, 18), 43: _Kind("F8_E4M3", 1, 1)}

# "Q4_K" for 12
def kind_name(kind: int) -> str:
    k = _KINDS.get(kind)
    return f"type {kind}" if k is None else k.name
# Bytes of n values of this type; n must be a multiple of its block size (32 for Q8_0, 256 for Q4_K...).
def kind_bytes(kind: int, n: int) -> int:
    k = _KINDS.get(kind)
    if k is None: raise ValueError(f"unknown tensor type {kind}")
    if n < 0 or n % k.block != 0: raise ValueError(f"{n} values do not fill blocks of {k.name}, which hold {k.block}")
    return n // k.block * k.size

class TensorInfo:
    name: str
    shape: list[int]    # as in the file: shape[0] is the length of a row, the last one changes slowest
    kind: int           # number of the ggml type, see kind_name()
    offset: int         # position in the file
    size: int           # in bytes
    def count(self) -> int:
        n = 1
        for d in self.shape: n *= d
        return n

# ---------------------------------------------------------------- the file

class Gguf:
    path: str
    version: int
    alignment: int
    meta: Meta
    tensors: dict[str, TensorInfo]      # in the order of the file
    data_start: int                     # end of the header
    file_size: int
    _f: BinaryFile
    _pos: int = 0
    # The bytes of a tensor as they are in the file
    def read(self, t: TensorInfo) -> list[u8]:
        if t.offset < 0 or t.size < 0 or t.offset > self.file_size - t.size: raise ValueError(f"{t.name}: outside of the file")
        self._seek(t.offset)
        b = self._f.read_bytes(t.size)
        self._pos += len(b)
        if len(b) != t.size: raise ValueError(f"{self.path}: the file ends inside of {t.name}")
        return b
    # All values of a tensor. For the types F32 F16 BF16 F64 I8..I64 Q4_0 Q4_1 Q5_0 Q5_1 Q8_0 Q2_K Q3_K Q4_K Q5_K Q6_K.
    def floats(self, t: TensorInfo) -> list[f32]:
        n = t.count()
        if kind_bytes(t.kind, n) != t.size: raise ValueError(f"{t.name}: {t.size} bytes do not match its shape")
        _check_decode(t.kind)
        b = self.read(t)
        out = [f32(0)] * n
        decode(t.kind, b, 0, n, out, 0)
        return out
    def _seek(self, at: int):
        if at < self._pos:
            self._f.close()
            self._f = open(self.path, "rb")
            self._pos = 0
        while self._pos < at:
            got = len(self._f.read_bytes(min(at - self._pos, 1 << 20)))
            if got == 0: raise ValueError(f"{self.path}: the file has become shorter")
            self._pos += got
    # A closed file can still be asked for its metadata.
    def close(self): self._f.close()
    def __enter__(self) -> Gguf: return self
    def __exit__(self): self.close()
    def __repr__(self) -> str: return f"Gguf({self.path!r}, {len(self.meta)} values, {len(self.tensors)} tensors)"

# The part of the header that has been read so far. need(n) makes sure that n more bytes are there.
class _Head:
    path: str
    f: BinaryFile
    size: int
    b: list[u8]
    i: int = 0
    def fail(self, text: str) -> ValueError: return ValueError(f"{self.path}: not a valid GGUF file: {text}")
    def need(self, n: int, what: str):
        if n < 0 or n > self.size - self.i: raise self.fail(f"{what} at byte {self.i} goes beyond the end of the file")
        if n > len(self.b) - self.i: self._more(n)
    def _more(self, n: int):
        end = self.i + n
        if end > _MAX_HEAD: raise self.fail("the header is larger than 1 GB")
        self.b.extend(self.f.read_bytes(max(end - len(self.b), len(self.b), 1 << 16)))
        if end > len(self.b): raise self.fail("the file has become shorter")
    def u32(self, what: str) -> int:
        self.need(4, what)
        self.i += 4
        return int(bits.u32_at(self.b, self.i - 4))
    # A length or number of things, each of which takes at least `width` bytes of the rest of the file
    def length(self, width: int, what: str) -> int:
        self.need(8, what)
        lo, hi = int(bits.u32_at(self.b, self.i)), int(bits.u32_at(self.b, self.i + 4))
        self.i += 8
        if hi >= 1 << 30 or (hi << 32 | lo) > (self.size - self.i) // width: raise self.fail(f"{what} at byte {self.i - 8} is too large")
        return hi << 32 | lo
    def text(self, what: str) -> str:
        n = self.length(1, what)
        self.need(n, what)
        self.i += n
        try: return self.b[self.i - n:self.i].decode()
        except ValueError: raise self.fail(f"{what} at byte {self.i - n} is not UTF-8")
    def value(self, key: str) -> _Value:
        kind = self.u32(key)
        if kind != _ARR: return _Value(kind, self._skip(kind, key), -1)
        item = self.u32(key)
        if item > _F64: raise self.fail(f"{key} has the unknown type {item}")
        n = self.length(_least(item), key)
        return _Value(item, self._items(item, n, key, 1), n)
    # Goes over one value and returns where it started
    def _skip(self, kind: int, key: str) -> int:
        at = self.i
        if kind > _F64: raise self.fail(f"{key} has the unknown type {kind}")
        if kind == _STR:
            n = self.length(1, key)
            self.need(n, key)
            self.i += n
        else:
            self.need(_WIDTH[kind], key)
            self.i += _WIDTH[kind]
            if kind == _BOOL and self.b[at] > 1: raise self.fail(f"{key} is a bool with the value {self.b[at]}")
        return at
    def _items(self, item: int, n: int, key: str, depth: int) -> int:
        at = self.i
        if item == _STR:
            for _ in range(n): self._skip(_STR, key)
        elif item == _ARR:
            if depth == _MAX_DEPTH: raise self.fail(f"{key}: lists inside of lists, {depth} levels deep")
            for _ in range(n):
                inner = self.u32(key)
                if inner > _F64: raise self.fail(f"{key} has the unknown type {inner}")
                self._items(inner, self.length(_least(inner), key), key, depth + 1)
        else:
            self.need(n * _WIDTH[item], key)
            self.i += n * _WIDTH[item]
        return at
# The smallest number of bytes of a value
def _least(kind: int) -> int: return 8 if kind == _STR else 12 if kind == _ARR else _WIDTH[kind]

# Reads the header: metadata and the list of tensors.
def open_gguf(path: str) -> Gguf:
    size = os.path.getsize(path)
    f = open(path, "rb")
    try: return _open(path, f, size)
    except Exception as e:
        f.close()
        raise e
def _open(path: str, f: BinaryFile, size: int) -> Gguf:
    h = _Head(path, f, size, [])
    if size < 24: raise h.fail("it is too short")
    if h.u32("the first number") != 0x46554747: raise h.fail("it does not start with GGUF")
    version = h.u32("version")
    if version > 0xFFFFFF: raise h.fail("big endian files are not supported")
    if version != 2 and version != 3: raise h.fail(f"version {version} is not supported")
    n_tensors = h.length(24, "the number of tensors")
    n_meta = h.length(13, "the number of metadata values")
    values: dict[str, _Value] = {}
    for _ in range(n_meta):
        key = h.text("a key")
        if key in values: raise h.fail(f"{key} appears twice")
        values[key] = h.value(key)
    tensors: dict[str, TensorInfo] = {}
    for _ in range(n_tensors):
        t = _tensor(h)
        if t.name in tensors: raise h.fail(f"tensor {t.name} appears twice")
        tensors[t.name] = t
    meta = Meta(h.b, values)
    align = meta.get_int("general.alignment", 32)
    if align < 8 or align % 8 != 0 or align > 1 << 30: raise h.fail(f"general.alignment is {align}")
    start = (h.i + align - 1) // align * align
    for t in tensors.values():
        if t.offset % align != 0: raise h.fail(f"tensor {t.name} is not aligned to {align} bytes")
        if t.offset > size - start - t.size: raise h.fail(f"tensor {t.name} goes beyond the end of the file")
        t.offset += start
    return Gguf(path, version, align, meta, tensors, start, size, f, _pos=len(h.b))
def _tensor(h: _Head) -> TensorInfo:
    name = h.text("the name of a tensor")
    dims = h.u32(name)
    if dims > 4: raise h.fail(f"tensor {name} has {dims} dimensions")
    h.need(dims * 8 + 12, name)
    shape = [h.length(1, "a dimension of " + name) for _ in range(dims)] if dims > 0 else [1]
    kind = h.u32(name)
    k = _KINDS.get(kind)
    if k is None: raise h.fail(f"tensor {name} has the unknown type {kind}")
    row = shape[0]
    if row % k.block != 0: raise h.fail(f"tensor {name}: rows of {row} values do not fill blocks of {k.name}")
    n = 1
    for d in shape:         # no value takes less than an eighth of a byte
        if d > 0 and n > h.size * 8 // d: raise h.fail(f"tensor {name} with the shape {shape} is larger than the file")
        n *= d
    lo, hi = h.u32(name), h.u32(name)
    if hi >= 1 << 30: raise h.fail(f"tensor {name} goes beyond the end of the file")
    return TensorInfo(name, shape, kind, hi << 32 | lo, n // k.block * k.size)

# ---------------------------------------------------------------- blocks

def _check_decode(kind: int):
    if kind not in [0, 1, 2, 3, 6, 7, 8, 10, 11, 12, 13, 14, 24, 25, 26, 27, 28, 30]:
        raise ValueError(f"tensors of type {kind_name(kind)} cannot be decoded")

@inline
def _half(b: list[u8], i: int) -> f32: return bits.f16_from(bits.u16_at(b, i))

# Decodes n values (whole blocks) of data[at:] into out[to:].
def decode(kind: int, data: list[u8], at: int, n: int, out: list[f32], to: int):
    _check_decode(kind)
    k = _KINDS[kind]
    if at < 0 or to < 0 or kind_bytes(kind, n) > len(data) - at or n > len(out) - to: raise ValueError("decode: outside of the data or of the result")
    b, blocks, step, size = data, n // k.block, k.block, k.size
    if kind == 0:
        for i in range(n): out[to + i] = bits.f32_at(b, at + 4 * i)
    elif kind == 1:
        for i in range(n): out[to + i] = _half(b, at + 2 * i)
    elif kind == 30:
        for i in range(n): out[to + i] = bits.bf16_from(bits.u16_at(b, at + 2 * i))
    elif kind == 28:
        for i in range(n): out[to + i] = f32(bits.f64_at(b, at + 8 * i))
    elif kind == 24:
        for i in range(n): out[to + i] = f32(b[at + i] ^ 128) - 128
    elif kind == 25:
        for i in range(n): out[to + i] = f32(_int(b, _I16, at + 2 * i))
    elif kind == 26:
        for i in range(n): out[to + i] = f32(bits.i32_at(b, at + 4 * i))
    elif kind == 27:
        for i in range(n): out[to + i] = f32(_int(b, _I64, at + 8 * i))
    else:
        for i in range(blocks):
            p, o = at + i * size, to + i * step
            if kind == 8:
                d = _half(b, p)
                for j in range(32): out[o + j] = d * (f32(b[p + 2 + j] ^ 128) - 128)
            elif kind == 14: _q6_k(b, p, out, o)
            elif kind == 12: _q4_k(b, p, out, o)
            elif kind == 13: _q5_k(b, p, out, o)
            elif kind == 10: _q2_k(b, p, out, o)
            elif kind == 11: _q3_k(b, p, out, o)
            elif kind == 2: _q4_0(b, p + 2, _half(b, p), out, o)
            elif kind == 3: _q4_1(b, p + 4, _half(b, p), _half(b, p + 2), out, o)
            elif kind == 6: _q5_0(b, p + 2, _half(b, p), out, o)
            else: _q5_1(b, p + 4, _half(b, p), _half(b, p + 2), out, o)

def _q4_0(b: list[u8], p: int, d: f32, out: list[f32], o: int):
    for j in range(16):
        out[o + j] = d * (f32(b[p + j] & 15) - 8)
        out[o + 16 + j] = d * (f32(b[p + j] >> 4) - 8)
def _q4_1(b: list[u8], p: int, d: f32, m: f32, out: list[f32], o: int):
    for j in range(16):
        out[o + j] = d * f32(b[p + j] & 15) + m
        out[o + 16 + j] = d * f32(b[p + j] >> 4) + m
# The fifth bits of the 32 values are in four bytes of their own.
@inline
def _q5(b: list[u8], p: int, high: int, j: int) -> f32:
    v = int(b[p + 4 + (j & 15)])
    return f32((v & 15 if j < 16 else v >> 4) | (high >> j & 1) << 4)
def _q5_0(b: list[u8], p: int, d: f32, out: list[f32], o: int):
    high = int(bits.u32_at(b, p))
    for j in range(32): out[o + j] = d * (_q5(b, p, high, j) - 16)
def _q5_1(b: list[u8], p: int, d: f32, m: f32, out: list[f32], o: int):
    high = int(bits.u32_at(b, p))
    for j in range(32): out[o + j] = d * _q5(b, p, high, j) + m
# Q4_K and Q5_K keep eight scales and eight offsets of 6 bits in 12 bytes.
def _scale6(b: list[u8], s: int, j: int) -> int:
    return int(b[s + j]) & 63 if j < 4 else int(b[s + j + 4]) & 15 | int(b[s + j - 4]) >> 6 << 4
def _offset6(b: list[u8], s: int, j: int) -> int:
    return int(b[s + j + 4]) & 63 if j < 4 else int(b[s + j + 4]) >> 4 | int(b[s + j]) >> 6 << 4
def _q4_k(b: list[u8], p: int, out: list[f32], o: int):
    d, m = _half(b, p), _half(b, p + 2)
    for j in range(4):
        d1, m1 = d * f32(_scale6(b, p + 4, 2 * j)), m * f32(_offset6(b, p + 4, 2 * j))
        d2, m2 = d * f32(_scale6(b, p + 4, 2 * j + 1)), m * f32(_offset6(b, p + 4, 2 * j + 1))
        q, w = p + 16 + 32 * j, o + 64 * j
        for l in range(32): out[w + l] = d1 * f32(b[q + l] & 15) - m1
        for l in range(32): out[w + 32 + l] = d2 * f32(b[q + l] >> 4) - m2
def _q5_k(b: list[u8], p: int, out: list[f32], o: int):
    d, m = _half(b, p), _half(b, p + 2)
    for j in range(4):
        d1, m1 = d * f32(_scale6(b, p + 4, 2 * j)), m * f32(_offset6(b, p + 4, 2 * j))
        d2, m2 = d * f32(_scale6(b, p + 4, 2 * j + 1)), m * f32(_offset6(b, p + 4, 2 * j + 1))
        h, q, w = p + 16, p + 48 + 32 * j, o + 64 * j
        for l in range(32):
            v, up = int(b[q + l]), int(b[h + l]) >> 2 * j
            out[w + l] = d1 * f32(v & 15 | (up & 1) << 4) - m1
            out[w + 32 + l] = d2 * f32(v >> 4 | (up & 2) << 3) - m2
def _q6_k(b: list[u8], p: int, out: list[f32], o: int):
    d = _half(b, p + 208)
    for half in range(2):
        q, h, w = p + 64 * half, p + 128 + 32 * half, o + 128 * half
        for part in range(4):
            low, up = q + 32 * (part & 1), 2 * part
            for s in range(2):
                e = d * (f32(b[p + 192 + 8 * half + 2 * part + s] ^ 128) - 128)
                f, x, y, z = w + 32 * part + 16 * s, low + 16 * s, h + 16 * s, 4 * (part >> 1)
                for l in range(16): out[f + l] = e * f32((int(b[x + l]) >> z & 15 | (int(b[y + l]) >> up & 3) << 4) - 32)
def _q2_k(b: list[u8], p: int, out: list[f32], o: int):
    d, m = _half(b, p + 80), _half(b, p + 82)
    for g in range(16):
        s = int(b[p + g])
        e, z = d * f32(s & 15), m * f32(s >> 4)
        q, up, w = p + 16 + 32 * (g >> 3) + 16 * (g & 1), (g >> 1 & 3) * 2, o + 16 * g
        for l in range(16): out[w + l] = e * f32(int(b[q + l]) >> up & 3) - z
def _q3_k(b: list[u8], p: int, out: list[f32], o: int):
    d, s = _half(b, p + 108), p + 96
    for g in range(16):
        # four bits of a scale in the first 8 bytes, two more in the last 4
        low = int(b[s + (g & 7)]) >> (g >> 3) * 4 & 15
        e = d * f32((low | (int(b[s + 8 + (g & 3)]) >> (g >> 2) * 2 & 3) << 4) - 32)
        q, up, h, bit, w = p + 32 + 32 * (g >> 3) + 16 * (g & 1), (g >> 1 & 3) * 2, p + 16 * (g & 1), g >> 1, o + 16 * g
        for l in range(16): out[w + l] = e * f32((int(b[q + l]) >> up & 3) + (int(b[h + l]) >> bit & 1) * 4 - 4)

# ---------------------------------------------------------------- the models of Ollama

# The path of the model file: `name` itself when it is a file, otherwise the model that Ollama has under this name ("gemma3:270m",
# "user/model:tag"). Ollama keeps its models in the folder of the environment variable OLLAMA_MODELS or in ~/.ollama/models.
def find_model(name: str) -> str: return name if os.path.isfile(name) else find_blob(name, "model")

# The file of another part of a model of Ollama: "template", "params", "license", "projector"...
def find_blob(name: str, part: str) -> str:
    env = os.environ.get("OLLAMA_MODELS", "")
    root = env if env else os.path.join(os.path.expanduser("~"), ".ollama", "models")
    if "\\" in name or name.endswith(".gguf"): raise FileNotFoundError(f"no such file: {name!r}")
    path, tag = name, "latest"
    colon = name.rfind(":")
    if colon > name.rfind("/"): path, tag = name[:colon], name[colon + 1:]
    parts = path.split("/")
    if len(parts) == 1: parts.insert(0, "library")
    if len(parts) == 2: parts.insert(0, "registry.ollama.ai")
    parts.append(tag)
    for p in parts:
        if len(parts) != 4 or not _plain(p): raise FileNotFoundError(f"neither a file nor the name of a model: {name!r}")
    file = os.path.join(root, "manifests", parts[0], parts[1], parts[2], parts[3])
    if not os.path.isfile(file): raise FileNotFoundError(f"Ollama has no model {name!r} (no file {file!r}); get it with: ollama pull {name}")
    digest = _layer(root, _load(file), part)
    if digest is None: raise FileNotFoundError(f"the model {name!r} of Ollama has no part {part!r}")
    blob = _blob(root, digest)
    if not os.path.isfile(blob): raise FileNotFoundError(f"the model {name!r} of Ollama is incomplete: {blob!r} is missing")
    return blob
def _plain(s: str) -> bool:
    if not s or s.startswith("."): return False
    return all(c.isalnum() or c in "._-" for c in s)
def _load(path: str) -> json.Value:
    with open(path, encoding="utf-8") as f: return json.loads(f.read())
def _blob(root: str, digest: str) -> str:
    d = digest.replace(":", "-", 1)
    if not _plain(d): raise ValueError(f"Ollama manifest: strange digest {digest!r}")
    return os.path.join(root, "blobs", d)
# A manifest lists the parts, or other manifests for different programs; then the first one with a GGUF file counts.
def _layer(root: str, m: json.Value, part: str) -> str?:
    inner: list[str] = []
    for key in ["layers", "manifests"]:
        for v in (m.get(key)?.as_list()) ?? []:
            kind, digest = (v.get("mediaType")?.as_str()) ?? "", (v.get("digest")?.as_str()) ?? ""
            if kind == "application/vnd.ollama.image." + part: return digest
            if kind.endswith("manifest.v2+json") or kind.endswith("manifest.list.v2+json"): inner.append(digest)
    for d in inner:
        if not os.path.isfile(_blob(root, d)): continue
        v = _load(_blob(root, d))
        if ((v.get("format")?.as_str()) ?? "gguf") != "gguf": continue
        found = _layer(root, v, part)
        if found is not None: return found
    return None
