# The arithmetic of language models: products of big quantised matrices with vectors, and the small functions between them.
#
#     w = make_matrix([cols, rows], 12, data)     # a tensor of a GGUF file: its shape, its type number, its bytes
#     w.mul(x, n, out)                            # out[k * rows + r] = sum over c of W[r][c] * x[k * cols + c], for n vectors
#     w.row(i, out)                               # row i as floats, the vector of token i
#     attend(...), rms_norm(...), softmax(...), gelu(...)    # see below
#
# Types: F32 (0), F16 (1), Q4_0 (2), Q8_0 (8), Q4_K (12), Q6_K (14), BF16 (30).
#
# How the product works. Quantised weights stay integers. The input vector is rounded to 8 bits with one factor per block of columns, as
# ggml does it, so a row is a sum of integer products with few floats in between. The rows are packed in panels of 16, where four
# neighbours of row 0 are followed by the same four of row 1, and so on: 64 bytes hold 16 rows times 4 columns, and the instruction
# VPDPBUSD multiplies them with four elements of x at once, giving 16 sums. Nothing has to be added across a vector. A panel is about as
# big as the rows it was made of, because the speed for one vector is the speed at which the weights arrive from memory; for that reason
# weights of 4 and 6 bits are unpacked only inside the loop. The layouts:
#   Q4_K   per 256 columns 2368 bytes: f16 d[16], f16 dmin[16], u8 scale[8][16], u8 min[4][16][2], weights[32][16][4], two in a byte
#   Q6_K   per 256 columns 3392 bytes: f16 d[16], 32 bytes unused, i8 scale[16][16], weights[16][3][16][4], four in three bytes
#   Q8_0   f16 d[blocks][16], filled up to 64 bytes, then per 32 columns weights[8][16][4], 128 added
#   Q4_0   the same with weights[4][16][4], two in a byte, 8 added
#   F32, F16, BF16   weights[cols][16]; F16 becomes F32
# The loops over a panel are in simd.h. Panels are shared out to the cores with 'parallel for'.
#
# Many vectors at once are much cheaper than one after the other: the weights are read once for all of them. 32 to 128 are a good number for
# a prompt; the results are the same bits as one by one. mul() keeps its working memory in the matrix, so two threads cannot share one.

import bits, simd
import llm.gguf as gguf

F32 = 0
F16 = 1
Q4_0 = 2
Q8_0 = 8
Q4_K = 12
Q6_K = 14
BF16 = 30

# The externs write without the checks of simd.cyp, and the compiler does not see what they write: inside a parallel loop every iteration has
# to keep to its own part of the result. The callers below check the ranges.
extern "simd.h" def cyx_skip(x: list[u8]) -> int threadsafe
extern "simd.h" def cyx_copy8(x: list[u8], i: int, y: list[u8], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_quantise(x: list[f32], i: int, n: int, block: int, group: int, q: list[i8], qi: int, d: list[f32], di: int, s: list[i16], si: int) threadsafe changes q, d, s
extern "simd.h" def cyx_panels(kind: int, w: list[u8], at: int, size: int, lo: int, hi: int, rows: int, cols: int, q: list[i8], s: list[i16], d: list[f32], k: int, n: int, out: list[f32]) threadsafe changes out
extern "simd.h" def cyx_float_panels(kind: int, w: list[u8], at: int, size: int, lo: int, hi: int, rows: int, cols: int, x: list[f32], k: int, n: int, out: list[f32]) threadsafe changes out

# Name of a type, columns per block, bytes per block
def type_info(kind: int) -> (str, int, int):
    if kind == F32: return "F32", 1, 4
    if kind == F16: return "F16", 1, 2
    if kind == BF16: return "BF16", 1, 2
    if kind == Q4_0: return "Q4_0", 32, 18
    if kind == Q8_0: return "Q8_0", 32, 34
    if kind == Q4_K: return "Q4_K", 256, 144
    if kind == Q6_K: return "Q6_K", 256, 210
    raise ValueError(f"tensors of type {kind} are not supported (only F32, F16, BF16, Q4_0, Q8_0, Q4_K and Q6_K)")
# Bytes of one row
def row_bytes(kind: int, cols: int) -> int:
    name, block, size = type_info(kind)
    if cols % block != 0: raise ValueError(f"a row of {cols} elements is not a multiple of the {block} of a {name} block")
    return cols // block * size

# ---------------------------------------------------------------- reading rows

@inline
def _half(b: list[u8], i: int) -> f32: return bits.f16_from(bits.u16_at(b, i))
# The 6-bit scale and minimum of block g (of 8) in the 12 bytes from p on, of a Q4_K block
@inline
def _scale(b: list[u8], p: int, g: int) -> int:
    if g < 4: return int(b[p + g]) & 63
    return int(b[p + g + 4]) & 15 | int(b[p + g - 4]) >> 6 << 4
@inline
def _low(b: list[u8], p: int, g: int) -> int:
    if g < 4: return int(b[p + g + 4]) & 63
    return int(b[p + g + 4]) >> 4 | int(b[p + g]) >> 6 << 4

@inline
def _signed(v: u8) -> int: return int(v) - 256 if v > 127 else int(v)

# ---------------------------------------------------------------- packing 16 rows

# The rows start at data[at], `step` bytes apart; there may be fewer than 16 of them, the others are zero. (`*% 16` is a shift of a u8.)
def _pack_q4k(data: list[u8], at: int, step: int, rows: int, blocks: int) -> list[u8]:
    out = bytes(blocks * 2368)
    for r in range(rows):
        for b in range(blocks):
            p, o = at + r * step + b * 144, b * 2368
            for k in range(2):
                out[o + 2 * r + k] = data[p + k]
                out[o + 32 + 2 * r + k] = data[p + 2 + k]
            for g in range(8):
                out[o + 64 + 16 * g + r] = u8(_scale(data, p + 4, g))
                out[o + 192 + 32 * (g // 2) + 2 * r + g % 2] = u8(_low(data, p + 4, g))
                q, t, shift = p + 16 + g // 2 * 32, o + 320 + g * 256 + 4 * r, u8(4 * (g & 1))
                for v in range(4):
                    for c in range(4):
                        out[t + 64 * v + c] = data[q + 8 * v + c] >> shift & 15 | (data[q + 8 * v + 4 + c] >> shift & 15) *% 16
    return out
def _pack_q6k(data: list[u8], at: int, step: int, rows: int, blocks: int) -> list[u8]:
    out = bytes(blocks * 3392)
    for r in range(rows):
        for b in range(blocks):
            p, o = at + r * step + b * 210, b * 3392
            out[o + 2 * r] = data[p + 208]
            out[o + 2 * r + 1] = data[p + 209]
            for g in range(16):
                out[o + 64 + 16 * g + r] = data[p + 192 + g]
                half, part, k = g // 8, g // 2 % 4, g % 2 * 16
                q, h = p + half * 64 + (part & 1) * 32 + k, p + 128 + half * 32 + k
                s, s2, t = u8(part // 2 * 4), u8(part * 2), o + 320 + g * 192 + 4 * r
                for c in range(4):
                    last = data[q + 12 + c] >> s & 15 | (data[h + 12 + c] >> s2 & 3) *% 16
                    out[t + c] = data[q + c] >> s & 15 | (data[h + c] >> s2 & 3) *% 16 | (last & 3) *% 64
                    out[t + 64 + c] = data[q + 4 + c] >> s & 15 | (data[h + 4 + c] >> s2 & 3) *% 16 | (last >> 2 & 3) *% 64
                    out[t + 128 + c] = data[q + 8 + c] >> s & 15 | (data[h + 8 + c] >> s2 & 3) *% 16 | (last >> 4) *% 64
    return out
def _pack_q80(data: list[u8], at: int, step: int, rows: int, blocks: int) -> list[u8]:
    head = (blocks * 32 + 63) // 64 * 64
    out = bytes(head + blocks * 512)
    for r in range(rows):
        for b in range(blocks):
            p, t = at + r * step + b * 34, head + b * 512 + 4 * r
            out[b * 32 + 2 * r] = data[p]
            out[b * 32 + 2 * r + 1] = data[p + 1]
            for v in range(8):
                for c in range(4): out[t + 64 * v + c] = data[p + 2 + 4 * v + c] ^ 128
    return out
def _pack_q40(data: list[u8], at: int, step: int, rows: int, blocks: int) -> list[u8]:
    head = (blocks * 32 + 63) // 64 * 64
    out = bytes(head + blocks * 256)
    for r in range(rows):
        for b in range(blocks):
            p, t = at + r * step + b * 18, head + b * 256 + 4 * r
            out[b * 32 + 2 * r] = data[p]
            out[b * 32 + 2 * r + 1] = data[p + 1]
            for v in range(4):
                shift, q = u8(v // 2 * 4), p + 2 + v % 2 * 8
                for c in range(4): out[t + 64 * v + c] = data[q + c] >> shift & 15 | (data[q + 4 + c] >> shift & 15) *% 16
    return out
def _pack_floats(kind: int, data: list[u8], at: int, step: int, rows: int, cols: int) -> list[u8]:
    size = 2 if kind == BF16 else 4
    out = bytes(cols * 16 * size)
    for r in range(rows):
        for c in range(cols):
            p, o = at + r * step + c * (2 if kind == F16 else size), (c * 16 + r) * size
            if kind == F16:
                v = int(bits.f32_bits(_half(data, p)))
                for k in range(4): out[o + k] = u8(v >> 8 * k & 255)
            else:
                for k in range(size): out[o + k] = data[p + k]
    return out
def _panel_size(kind: int, cols: int) -> int:
    if kind == Q4_K: return cols // 256 * 2368
    if kind == Q6_K: return cols // 256 * 3392
    if kind == Q8_0: return (cols // 32 * 32 + 63) // 64 * 64 + cols * 16
    if kind == Q4_0: return (cols // 32 * 32 + 63) // 64 * 64 + cols * 8
    return cols * (32 if kind == BF16 else 64)
def _pack(kind: int, data: list[u8], at: int, step: int, rows: int, cols: int) -> list[u8]:
    if kind == Q4_K: return _pack_q4k(data, at, step, rows, cols // 256)
    if kind == Q6_K: return _pack_q6k(data, at, step, rows, cols // 256)
    if kind == Q8_0: return _pack_q80(data, at, step, rows, cols // 32)
    if kind == Q4_0: return _pack_q40(data, at, step, rows, cols // 32)
    return _pack_floats(kind, data, at, step, rows, cols)

# ---------------------------------------------------------------- matrices

# A product with fewer weights than this (times the number of vectors) runs on one core: starting a loop on all of them costs 2 to 5 us.
_ALONE = 200000
# Weights that one core takes at a time
_GRAIN = 100000

# The first of n vectors in group g of `groups`: a multiple of 4, because the kernels take 4 at a time
def _first(n: int, g: int, groups: int) -> int: return min(n, (n + 3) // 4 * g // groups * 4)

class Matrix:
    rows: int
    cols: int
    kind: int
    raw: list[u8]              # the bytes of the file, or empty when the matrix is packed
    data: list[u8] = []        # the panels, from data[at] on, which is a multiple of 64 in memory; `size` bytes each
    at: int = 0
    size: int = 0
    # the input vectors as 8-bit integers, their factors, and sums of neighbours
    q: list[i8] = []
    d: list[f32] = []
    s: list[i16] = []

    def __repr__(self) -> str: return f"Matrix({self.rows} x {self.cols}, {type_info(self.kind)[0]})"

    # Row i -> out[0:cols]
    def row(self, i: int, out: list[f32]):
        if i < 0 or i >= self.rows: raise IndexError(f"row {i} of a matrix with {self.rows} rows")
        if len(out) < self.cols: raise ValueError(f"a row has {self.cols} elements, the list for it {len(out)}")
        if len(self.raw) > 0: gguf.decode(self.kind, self.raw, i * row_bytes(self.kind, self.cols), self.cols, out, 0)
        else: self._unpack(i, out)

    # out[k * rows + r] = sum over c of W[r][c] * x[k * cols + c] for the n vectors in x
    def mul(self, x: list[f32], n: int, out: list[f32]):
        rows, cols, kind = self.rows, self.cols, self.kind
        if n < 0 or len(x) < n * cols or len(out) < n * rows:
            raise ValueError(f"{n} vectors for a matrix of {rows} x {cols} need lists of {n * cols} and {n * rows} elements, not {len(x)} and {len(out)}")
        if n == 0: return
        if x is out: raise ValueError("the result needs a list of its own")
        if len(self.data) == 0: self._pack()
        data, at, size, panels = self.data, self.at, self.size, (rows + 15) // 16
        # Pieces of the work: `down` groups of panels times `across` groups of vectors. There are several times more pieces than cores,
        # because some cores are slower than others, or busy.
        work = rows * cols * n
        pieces = 1 if work < _ALONE else min(96, work // _GRAIN + 1)
        down = min(panels, pieces)
        across = min((n + 3) // 4, (pieces + down - 1) // down)
        if kind == F32 or kind == F16 or kind == BF16:
            k2 = BF16 if kind == BF16 else F32
            if pieces == 1: cyx_float_panels(k2, data, at, size, 0, panels, rows, cols, x, 0, n, out)
            else:
                parallel for t in range(down * across):
                    p, v = t % down, _first(n, t // down, across)
                    cyx_float_panels(k2, data, at, size, p * panels // down, (p + 1) * panels // down, rows, cols, x, v, _first(n, t // down + 1, across) - v, out)
            return
        block = 32 if kind < 10 else 256
        group = 16 if kind == Q6_K else 32
        if len(self.q) < n * cols:
            self.q = [i8(0)] * (n * cols)
            self.d = [f32(0)] * (n * cols // block)
            self.s = [i16(0)] * (n * cols // group)
        q, d, s = self.q, self.d, self.s
        if n < 4 or n * cols < 8000:
            for k in range(n): cyx_quantise(x, k * cols, cols, block, group, q, k * cols, d, k * (cols // block), s, k * (cols // group))
        else:
            parallel for k in range(n): cyx_quantise(x, k * cols, cols, block, group, q, k * cols, d, k * (cols // block), s, k * (cols // group))
        if pieces == 1: cyx_panels(kind, data, at, size, 0, panels, rows, cols, q, s, d, 0, n, out)
        else:
            parallel for t in range(down * across):
                p, v = t % down, _first(n, t // down, across)
                cyx_panels(kind, data, at, size, p * panels // down, (p + 1) * panels // down, rows, cols, q, s, d, v, _first(n, t // down + 1, across) - v, out)

    def _pack(self):
        rows, cols, kind, raw = self.rows, self.cols, self.kind, self.raw
        step, size, panels = row_bytes(kind, cols), _panel_size(kind, cols), (rows + 15) // 16
        data = bytes(panels * size + 64)
        at = cyx_skip(data)
        parallel for p in range(panels):
            tile = _pack(kind, raw, p * 16 * step, step, min(16, rows - p * 16), cols)
            cyx_copy8(tile, 0, data, at + p * size, size)
        self.data, self.at, self.size = data, at, size
        self.raw = []

    def _unpack(self, i: int, out: list[f32]):
        w, r, kind, cols = self.data, i % 16, self.kind, self.cols
        p = self.at + i // 16 * self.size
        if kind == Q4_K:
            for b in range(cols // 256):
                o = p + b * 2368
                d, low = _half(w, o + 2 * r), _half(w, o + 32 + 2 * r)
                for g in range(8):
                    f, m, t = d * f32(w[o + 64 + 16 * g + r]), low * f32(w[o + 192 + 32 * (g // 2) + 2 * r + g % 2]), o + 320 + g * 256 + 4 * r
                    for v in range(4):
                        for c in range(4):
                            two = w[t + 64 * v + c]
                            out[b * 256 + g * 32 + v * 8 + c] = f * f32(two & 15) - m
                            out[b * 256 + g * 32 + v * 8 + 4 + c] = f * f32(two >> 4) - m
        elif kind == Q6_K:
            for b in range(cols // 256):
                o = p + b * 3392
                d = _half(w, o + 2 * r)
                for g in range(16):
                    f, t, j = d * f32(_signed(w[o + 64 + 16 * g + r])), o + 320 + g * 192 + 4 * r, b * 256 + g * 16
                    for c in range(4):
                        x, y, z = int(w[t + c]), int(w[t + 64 + c]), int(w[t + 128 + c])
                        out[j + c] = f * f32((x & 63) - 32)
                        out[j + 4 + c] = f * f32((y & 63) - 32)
                        out[j + 8 + c] = f * f32((z & 63) - 32)
                        out[j + 12 + c] = f * f32((x >> 6 | y >> 6 << 2 | z >> 6 << 4) - 32)
        elif kind == Q8_0 or kind == Q4_0:
            head = (cols + 63) // 64 * 64
            for b in range(cols // 32):
                d = _half(w, p + b * 32 + 2 * r)
                if kind == Q8_0:
                    for c in range(32): out[b * 32 + c] = d * f32(int(w[p + head + b * 512 + c // 4 * 64 + 4 * r + c % 4]) - 128)
                else:
                    for c in range(32): out[b * 32 + c] = d * f32((int(w[p + head + b * 256 + c // 8 * 64 + 4 * r + c % 4]) >> c // 4 % 2 * 4 & 15) - 8)
        elif kind == BF16:
            for c in range(cols): out[c] = bits.bf16_from(bits.u16_at(w, p + (c * 16 + r) * 2))
        else:
            for c in range(cols): out[c] = bits.f32_at(w, p + (c * 16 + r) * 4)

# shape as in the file: [length of a row, number of rows]. `data` must not be changed afterwards. With lookup=True the matrix keeps the
# bytes as they are until the first mul(): right for a table of vectors that is only read row by row. Otherwise it is packed at once.
def make_matrix(shape: list[int], kind: int, data: list[u8], lookup: bool = False) -> Matrix:
    if len(shape) < 1 or len(shape) > 2: raise ValueError(f"a matrix has one or two dimensions, not {shape}")
    cols, rows = shape[0], shape[1] if len(shape) == 2 else 1
    if cols < 1 or rows < 1 or len(data) != row_bytes(kind, cols) * rows:
        raise ValueError(f"a {type_info(kind)[0]} matrix of {rows} x {cols} does not have {len(data)} bytes")
    m = Matrix(rows, cols, kind, data)
    if not lookup: m._pack()
    return m

# ---------------------------------------------------------------- vectors

# These work on ranges of list[f32]: n elements from position i on (j in the second list); without n up to the end. In place, except dot.
def dot(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None) -> f32: return simd.dot(x, y, i, j, n)
# y[j + k] += f * x[i + k]
def axpy(f: f32, x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None): simd.axpy(f, x, y, i, j, n)
def scale(f: f32, x: list[f32], i: int = 0, n: int? = None): simd.scale(f, x, i, n)
def softmax(x: list[f32], i: int = 0, n: int? = None): simd.softmax(x, i, n)
# On all cores when there are many
def gelu(x: list[f32], i: int = 0, n: int? = None):
    k = len(x) - i if n is None else n
    if k < 20000: simd.gelu(x, i, k)
    else:
        simd.check(len(x), i, k)
        pieces = min(96, k // 5000)
        parallel for t in range(pieces):
            a = i + t * k // pieces
            simd.cyx_gelu(x, a, x, a, i + (t + 1) * k // pieces - a)
# x / sqrt(mean of the squares + eps), then times the weights w if there are any (w[0] belongs to x[i])
def rms_norm(x: list[f32], w: list[f32], eps: f32, i: int = 0, n: int? = None):
    k = len(x) - i if n is None else n
    if k <= 0: return
    f = float(simd.dot(x, x, i, i, k)) / float(k) + float(eps)
    simd.scale(f32(f ** -0.5), x, i, k)
    if len(w) > 0: simd.mul(w, x, 0, i, k)

# ---------------------------------------------------------------- attention

# Rows of keys that are read together. Sums over the rows are made per block and then added up, so the result is the same for one position
# as for many, and on any number of cores.
_BLOCK = 64

# Attention for n positions with `heads` heads of `dim` numbers. The query of head h at position t stands at q[(t * heads + h) * dim]; its
# result, sum over r of p[r] * value[r] with p = softmax(scale * query * key[r]), goes to the same place in `out`. Position t looks at the
# rows lo[t] <= r < hi[t] of the cache; row r of keys and values holds kv_heads vectors of `dim` numbers, from (r * kv_heads) * dim on, and
# neighbouring heads share one.
def attend(q: list[f32], n: int, heads: int, dim: int, keys: list[f32], values: list[f32], kv_heads: int, lo: list[int], hi: list[int], scale: f32, out: list[f32]):
    if n < 0 or heads < 1 or dim < 1 or kv_heads < 1 or heads % kv_heads != 0: raise ValueError(f"attend: {heads} heads, {kv_heads} of them with keys, {n} positions")
    size, wide, most, total = heads * dim, kv_heads * dim, 0, 0
    if len(q) < n * size or len(out) < n * size or len(lo) < n or len(hi) < n: raise ValueError(f"attend: {n} positions do not fit the lists")
    if q is out or keys is out or values is out: raise ValueError("the result needs a list of its own")
    rows = min(len(keys), len(values)) // wide
    for t in range(n):
        if lo[t] < 0 or hi[t] < lo[t] or hi[t] > rows: raise IndexError(f"attend: position {t} looks at the rows from {lo[t]} to {hi[t]} of {rows}")
        most = max(most, hi[t] - lo[t])
        total += hi[t] - lo[t]
    simd.cyx_fill(0.0, out, 0, n * size)
    if most == 0: return
    if n < 8 and total * size >= 60000:
        for t in range(n): _attend_one(q, t, heads, dim, keys, values, kv_heads, lo[t], hi[t], scale, out)
        return
    pieces = 1 if total * size < 60000 else min(n, 96)
    parallel for g in range(pieces):
        a, b = g * n // pieces, (g + 1) * n // pieces
        scores, part = [f32(0)] * ((b - a) * heads * most), [f32(0)] * dim
        first, last = min(lo[a:b]) // _BLOCK, (max(hi[a:b]) + _BLOCK - 1) // _BLOCK
        for block in range(first, last):
            for t in range(a, b):
                r, end = max(lo[t], block * _BLOCK), min(hi[t], (block + 1) * _BLOCK)
                if r < end:
                    for h in range(heads): simd.cyx_rows_dot(keys, (r * kv_heads + h * kv_heads // heads) * dim, wide, end - r, q, (t * heads + h) * dim, dim, scores, ((t - a) * heads + h) * most + r - lo[t])
        for t in range(a, b):
            for h in range(heads): _weights(scores, ((t - a) * heads + h) * most, hi[t] - lo[t], scale)
        for block in range(first, last):
            for t in range(a, b):
                r, end = max(lo[t], block * _BLOCK), min(hi[t], (block + 1) * _BLOCK)
                if r < end:
                    for h in range(heads):
                        simd.cyx_fill(0.0, part, 0, dim)
                        simd.cyx_rows_sum(scores, ((t - a) * heads + h) * most + r - lo[t], values, (r * kv_heads + h * kv_heads // heads) * dim, wide, end - r, dim, part, 0)
                        simd.cyx_add(part, 0, out, (t * heads + h) * dim, dim)

@inline
def _weights(scores: list[f32], at: int, n: int, scale: f32):
    simd.cyx_scale(scale, scores, at, scores, at, n)
    simd.cyx_softmax(scores, at, n)

# One position: the cores share the rows, so that each part of the cache is read only once for all heads.
def _attend_one(q: list[f32], t: int, heads: int, dim: int, keys: list[f32], values: list[f32], kv_heads: int, lo: int, hi: int, scale: f32, out: list[f32]):
    n, wide, size, first = hi - lo, kv_heads * dim, heads * dim, lo // _BLOCK
    blocks = (hi + _BLOCK - 1) // _BLOCK - first
    scores, parts = [f32(0)] * (heads * n), [f32(0)] * (blocks * size)
    parallel for b in range(blocks):
        r, end = max(lo, (first + b) * _BLOCK), min(hi, (first + b + 1) * _BLOCK)
        for h in range(heads): simd.cyx_rows_dot(keys, (r * kv_heads + h * kv_heads // heads) * dim, wide, end - r, q, (t * heads + h) * dim, dim, scores, h * n + r - lo)
    for h in range(heads): _weights(scores, h * n, n, scale)
    parallel for b in range(blocks):
        r, end = max(lo, (first + b) * _BLOCK), min(hi, (first + b + 1) * _BLOCK)
        for h in range(heads): simd.cyx_rows_sum(scores, h * n + r - lo, values, (r * kv_heads + h * kv_heads // heads) * dim, wide, end - r, dim, parts, b * size + h * dim)
    for b in range(blocks): simd.cyx_add(parts, b * size, out, t * size, size)
