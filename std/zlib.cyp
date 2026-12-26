# zlib: compressing and unpacking, with the names of Python's module. Written in Cypra (RFC 1950, 1951, 1952); no C library.
#
#   import zlib
#   small = zlib.compress(data, 6)                      # data: bytes or a str (its UTF-8 bytes); level 0 (none) ... 9 (smallest)
#   assert zlib.decompress(small) == data
#   zlib.crc32(b"hello"), zlib.adler32(b"hello")
#
#   d = zlib.decompressobj()                            # in parts, as they arrive
#   for part in parts: out.extend(d.decompress(part))
#
# wbits says what surrounds the data: 15 the header and checksum of zlib, -15 nothing ("raw deflate"), 31 those of gzip, 47 (only for unpacking) either of
# the two. Damaged data raises zlib.error with zlib's text, whatever the damage.
#
# compress() gives the same bytes as zlib 1.2 and 1.3, which most versions of Python contain (only level 0 may split its data in other places). The search for
# repetitions and the unpacking use words of 64 bits, so both are faster than that library.

import bits, sys
from bits import Block


# n bytes of a buffer to another place, which may be in the same one
@inline
def _move(src: list[u8], i: int, to: list[u8], k: int, n: int):
    if n > 0: to[k:k + n] = src[i:i + n]
# The n bytes that lie `dist` before place i once more at place i. A repetition may go on into itself: the last byte again and again when dist is 1.
@inline
def _repeat(out: list[u8], i: int, dist: int, n: int):
    if dist >= n: out[i:i + n] = out[i - dist:i - dist + n]
    else:
        for k in range(i, i + n): out[k] = out[k - dist]

class error(Exception): pass

DEFLATED = 8
MAX_WBITS = 15
DEF_BUF_SIZE = 16384
DEF_MEM_LEVEL = 8
Z_NO_COMPRESSION = 0
Z_BEST_SPEED = 1
Z_BEST_COMPRESSION = 9
Z_DEFAULT_COMPRESSION = -1
Z_DEFAULT_STRATEGY = 0
Z_FILTERED = 1
Z_HUFFMAN_ONLY = 2
Z_RLE = 3
Z_FIXED = 4
Z_NO_FLUSH = 0
Z_PARTIAL_FLUSH = 1
Z_SYNC_FLUSH = 2
Z_FULL_FLUSH = 3
Z_FINISH = 4
Z_BLOCK = 5
Z_TREES = 6
# The system that a gzip header names: as the zlib of CPython there
_OS = 10 if sys.platform == "win32" else 19 if sys.platform == "darwin" else 3

def _bytes(data) -> bytes:
    if isinstance(data, str): return data.encode()
    else: return data

# Checksums; `value` is the one of the bytes before
def crc32(data, value: int = 0) -> int:
    b = _bytes(data)
    return _crc32(b, 0, len(b), value & 0xFFFFFFFF)
def adler32(data, value: int = 1) -> int:
    b = _bytes(data)
    return _adler32(b, 0, len(b), value & 0xFFFFFFFF)

# The remainder of a byte that is followed by 0 to 7 zeros: eight tables, one behind the other, so that eight bytes go in at once
def _remainders() -> list[u32]:
    t: list[u32] = []
    for i in range(256):
        c = u32(i)
        for _ in range(8): c = c >> 1 ^ (0xEDB88320 if c & 1 else 0)
        t.append(c)
    for i in range(1792): t.append(t[i] >> 8 ^ t[int(t[i] & 255)])
    return t
_CRC = _remainders()
@inline
def _eight(t: list[u32], v: u64) -> u32:
    return t[int(v & 255) + 1792] ^ t[int(v >> 8 & 255) + 1536] ^ t[int(v >> 16 & 255) + 1280] ^ t[int(v >> 24 & 255) + 1024] ^ t[int(v >> 32 & 255) + 768] ^ t[int(v >> 40 & 255) + 512] ^ t[int(v >> 48 & 255) + 256] ^ t[int(v >> 56)]
# Sixteen bytes move on over 16 or 64 others: a product for each half, whose sum has the same remainder
@inline
def _over(x: Block, k: Block, next: Block) -> Block: return bits.clmul_low(x, k) ^ bits.clmul_high(x, k) ^ next
# CRC-32 of n bytes from b[i] on. (The method and the four numbers: Intel, "Fast CRC computation for generic polynomials using PCLMULQDQ")
def _crc32(b: bytes, i: int, n: int, start: int) -> int:
    c, end, t = ~u32(start), i + n, _CRC
    if n >= 64 and bits.has_clmul():
        k = Block(0x154442bd4, 0x1c6e41596)
        p, q = bits.block_at(b, i) ^ Block(u64(c), 0), bits.block_at(b, i + 16)
        r, s = bits.block_at(b, i + 32), bits.block_at(b, i + 48)
        i += 64
        while i + 64 <= end:
            p, q = _over(p, k, bits.block_at(b, i)), _over(q, k, bits.block_at(b, i + 16))
            r, s = _over(r, k, bits.block_at(b, i + 32)), _over(s, k, bits.block_at(b, i + 48))
            i += 64
        k = Block(0x1751997d0, 0x0ccaa009e)
        p = _over(_over(_over(p, k, q), k, r), k, s)
        while i + 16 <= end:
            p = _over(p, k, bits.block_at(b, i))
            i += 16
        c = _eight(t, p.hi ^ u64(_eight(t, p.lo)))
    while i + 8 <= end:
        c = _eight(t, bits.u64_at(b, i) ^ u64(c))
        i += 8
    while i < end:
        c = c >> 8 ^ t[int((c ^ u32(b[i])) & 255)]
        i += 1
    return int(~c)
# s = 1 + all bytes, t = the sum of all s, both modulo 65521: a byte counts in t as often as there are bytes from it on. So rows of 32 bytes are added up
# in columns, and every row also counts 32 times for each row that follows it
def _adler32(b: bytes, i: int, n: int, start: int) -> int:
    s, t, end = start & 0xFFFF, start >> 16 & 0xFFFF, i + n
    while end - i >= 32:
        rows = min(end - i >> 5, 257)           # (the sums of so many bytes fit into 16 bits)
        t += s * rows * 32
        sum, before = Block(0, 0), Block(0, 0)
        c0, c1, c2, c3 = sum, sum, sum, sum
        for _ in range(rows):
            x, y = bits.block_at(b, i), bits.block_at(b, i + 16)
            before = bits.add_u64(before, sum)
            sum = bits.add_u64(sum, bits.add_u64(bits.sum_bytes(x), bits.sum_bytes(y)))
            c0, c1 = bits.add_u16(c0, bits.low_bytes(x)), bits.add_u16(c1, bits.high_bytes(x))
            c2, c3 = bits.add_u16(c2, bits.low_bytes(y)), bits.add_u16(c3, bits.high_bytes(y))
            i += 32
        t += 32 * int(before.lo + before.hi) + _weighed(c0, 32) + _weighed(c1, 24) + _weighed(c2, 16) + _weighed(c3, 8)
        s = (s + int(sum.lo + sum.hi)) % 65521
        t %= 65521
    while i < end:
        s += int(b[i])
        t += s
        i += 1
    return t % 65521 << 16 | s % 65521
# Eight sums of u16, the first one k times, the next one k - 1 times ...
def _weighed(c: Block, k: int) -> int:
    t = 0
    for j in range(4): t += (k - j) * int(c.lo >> 16 * j & 0xFFFF) + (k - 4 - j) * int(c.hi >> 16 * j & 0xFFFF)
    return t

# ---------------------------------------------------------------- tables of prefix codes
# An entry of a table for unpacking, found by the next 11 (for distances 8) bits of the input, tells everything about a symbol:
#   bits 0..5    how many bits it takes, with its extra bits
#   bits 8..11   how many of them are the code itself
#   bits 12..15  _LITERAL: a byte; _END: end of the block; _MORE: the code is longer, look into a second table; _BAD: no such code
#   bits 16..30  the byte, the smallest length or distance, or the place of the second table (then bits 8..11 are the number of its index bits)

_LITERAL = 0x8000
_MORE = 0x4000
_END = 0x2000
_BAD = 0x1000
_SPECIAL = 0x7000

# The smallest length of the symbols 257 ... and the number of extra bits; then the same for distances
@inline
def _length_info(s: int) -> (int, int):
    if s < 8: return s + 3, 0
    if s == 28: return 258, 0
    e = (s >> 2) - 1
    return ((4 | s & 3) << e) + 3, e
@inline
def _dist_info(s: int) -> (int, int):
    if s < 4: return s + 1, 0
    e = (s >> 1) - 1
    return ((2 | s & 1) << e) + 1, e

def _reverse(code: int, n: int) -> int:
    r = 0
    for _ in range(n):
        r = r << 1 | code & 1
        code >>= 1
    return r

# Fills `table` for the code whose symbols have `lengths[at:at + n]` bits; kind 0: letters and lengths, 1: distances, 2: the code of the code lengths.
# False when no such code exists; like zlib, codes with gaps are refused, but for a single code of one bit
def _make_table(table: list[u32], lengths: list[u8], at: int, n: int, kind: int) -> bool:
    index = 11 if kind == 0 else 8 if kind == 1 else 7
    count, first = [0] * 16, [0] * 16
    for i in range(at, at + n): count[lengths[i]] += 1
    left, most = 1, 0
    for k in range(1, 16):
        left = left * 2 - count[k]
        if left < 0: return False
        if count[k] > 0: most = k
        if k < 15: first[k + 1] = (first[k] + count[k]) << 1
    if most == 0 and kind == 2:
        # no symbols at all: zlib lets that pass, and every bit says "length 0" then
        del table[1 << index:]
        while len(table) < 1 << index: table.append(0)
        for i in range(1 << index): table[i] = u32(_LITERAL | 1 << 8 | 1)
        return True
    if left > 0 and (kind == 2 or most > 1): return False
    size = 1 << index
    del table[size:]
    while len(table) < size: table.append(0)
    if left > 0:
        for i in range(size): table[i] = u32(_BAD | 1)
    # the second tables: all codes that begin with the same `index` bits share one, big enough for the longest of them
    sub = [0] * size if most > index else [0]
    if most > index:
        for i in range(at, at + n):
            k = int(lengths[i])
            if k > index:
                # (codes of one length are consecutive, so the first code of a length can be counted on here)
                p = _reverse(first[k] >> k - index, index)
                sub[p] = max(sub[p], k - index)
                first[k] += 1
        for k in range(index + 1, 16): first[k] -= count[k]
        for p in range(size):
            if sub[p] > 0:
                table[p] = u32(len(table) << 16 | _MORE | sub[p] << 8 | index)
                for _ in range(1 << sub[p]): table.append(u32(_BAD | 1))
    for i in range(n):
        k = int(lengths[at + i])
        if k == 0: continue
        if kind == 2: e = i << 16 | _LITERAL | k << 8 | k
        elif kind == 1:
            base, extra = _dist_info(i)
            e = base << 16 | k << 8 | k + extra if i < 30 else _BAD | k << 8 | k
        elif i < 256: e = i << 16 | _LITERAL | k << 8 | k
        elif i == 256: e = _END | k << 8 | k
        else:
            base, extra = _length_info(i - 257)
            e = base << 16 | k << 8 | k + extra if i < 286 else _BAD | k << 8 | k
        r = _reverse(first[k], k)
        first[k] += 1
        x = u32(e)
        if k <= index:
            for p in range(r, size, 1 << k): table[p] = x
        else:
            s = int(table[r & size - 1])
            start, m = s >> 16, s >> 8 & 15
            # after the first `index` bits only the rest of the code counts
            x = u32(e & ~0xF3F | k - index << 8 | (e & 63) - index)
            for p in range(start + (r >> index), start + (1 << m), 1 << k - index): table[p] = x
    return True

_ORDER: tuple[int, ...] = (16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15)

# ---------------------------------------------------------------- unpacking

_HEADER = 0
_BLOCK = 1
_STORED = 2
_CODES = 3
_CHECK = 4
_LENGTH = 5
_DONE = 6

# The numbers that zlib takes for a window
def _window(wbits: int) -> bool: return wbits in (0, 16, 32) or 8 <= wbits <= 15 or -15 <= wbits <= -8 or 24 <= wbits <= 31 or 40 <= wbits <= 47

# The state of one stream. `inp` holds the bytes that were not used yet and 32 zeros behind them, so that eight bytes can be read at a time; `place` is
# the number of bits used. `out` holds the result and before it at most 32 KB of older output; behind place `op` it has room to write into
class _Unpacker:
    def __init__(self, wbits: int, zdict: bytes):
        if not _window(wbits): raise ValueError("Invalid initialization option")
        self.wbits = wbits
        self.zdict = zdict
        self.inp: bytes = [0] * 32
        self.size = 0
        self.place = 0
        self.seen = 0                   # when a call ends: the bits that were looked at. The output may be full, and yet the next symbol has been read
        self.out: bytes = []
        self.op = 0
        self.given = 0                  # the output before this place has been handed out
        self.limit = 0                  # and not more than up to here is wanted now
        self.mode = _BLOCK if wbits < 0 else _HEADER
        self.gzip = False
        self.last = False
        self.stored = 0
        self.check = 1                  # checksum of the output before place `checked`
        self.checked = 0
        self.total = 0
        self.lit: list[u32] = []
        self.dist: list[u32] = []
        self.wrong = ""                 # what is wrong with the stream: once found, every call says it
        k = abs(wbits) & 15
        self.small = 1 << k if 0 < k < 15 else 0        # the size of a window of less than 32 KB
        self.careful = False            # the codes of this block can reach further back than that
        self.base = self.block = 0      # for _reach
        self.room = _ROOMS[0]
        if wbits < 0 and zdict: self._dictionary()
    # Text to refer back to, as if it had been unpacked before
    def _dictionary(self):
        self.out = self.zdict[-32768:]
        self.op = self.checked = self.given = len(self.out)
        self.limit += self.op

    # `used`: so many bits more were looked at to find that out. They count as used
    def _bad(self, what: str, used: int = 0) -> error:
        self.wrong = "Error -3 while decompressing data: " + what
        self.place += used
        return error(self.wrong)
    # The next n <= 32 bits without using them up; the caller checks with _have that they exist
    def _peek(self, n: int) -> int: return int(bits.u64_at(self.inp, self.place >> 3) >> (self.place & 7) & (u64(1) << n) - 1)
    def _have(self, n: int) -> bool: return self.place + n <= self.size * 8
    def _take(self, n: int) -> int:
        v = self._peek(n)
        self.place += n
        return v
    def feed(self, data: bytes, at: int = 0):
        old = self.place >> 3
        rest, n = self.size - old, len(data) - at
        inp = [u8(0)] * (rest + n + 32)
        _move(self.inp, old, inp, 0, rest)
        _move(data, at, inp, rest, n)
        self.inp = inp
        self.size = rest + n
        self.place &= 7
    # Room for n more bytes, and 300 for the longest match
    def _grow(self, n: int):
        want = self.op + n + 300
        if len(self.out) >= want: return
        bigger = [u8(0)] * max(want, len(self.out) * 2)
        _move(self.out, 0, bigger, 0, self.op)
        self.out = bigger

    # Unpacks until the end, until the input ends, or until there are `most` new bytes; True at the end of the stream
    def run(self, most: int, first: int = 0) -> bool:
        if self.wrong: raise error(self.wrong)
        self.limit = self.given + most
        self.base, self.block = self.given, 0
        self.room = first or _ROOMS[0]
        while True:
            self.seen = self.size * 8       # what is not there completely has been looked at to the end
            if self.mode == _CODES:
                if not self._codes(self.limit): return False
                self.mode = _CHECK if self.last else _BLOCK
            elif self.mode == _BLOCK:
                if not self._block(): return False
            elif self.mode == _STORED:
                n = max(min(self.stored, self.size - (self.place >> 3), self.limit - self.op), 0)
                self._grow(n)
                _move(self.inp, self.place >> 3, self.out, self.op, n)
                self.op += n
                self.place += n * 8
                self.stored -= n
                if self.stored > 0:
                    if self.op >= self.limit: self.seen = self.place
                    return False
                self.mode = _CHECK if self.last else _BLOCK
            elif self.mode == _HEADER:
                if not self._header(): return False
            elif self.mode == _CHECK:
                if self.wbits >= 0:
                    n = self.place + 7 & ~7
                    if n + 32 > self.size * 8: return False
                    self.place = n
                    self.sum_up()
                    want = self._take(32)
                    if not self.gzip: want = (want & 255) << 24 | (want >> 8 & 255) << 16 | (want >> 16 & 255) << 8 | want >> 24
                    if want != self.check: raise self._bad("incorrect data check")
                self.mode = _LENGTH if self.gzip else _DONE
            elif self.mode == _LENGTH:
                if not self._have(32): return False
                if self._take(32) != self.total & 0xFFFFFFFF: raise self._bad("incorrect length check")
                self.mode = _DONE
            else: return True
    # The checksum of the output so far
    def sum_up(self):
        n = self.op - self.checked
        if self.wbits >= 0: self.check = _crc32(self.out, self.checked, n, self.check) if self.gzip else _adler32(self.out, self.checked, n, self.check)
        self.total += n
        self.checked = self.op

    def _header(self) -> bool:
        if not self._have(16): return False
        a = self._peek(16)
        kind = self.wbits >> 4          # 0: zlib, 1: gzip, 2: one of them
        if kind >= 1 and a == 0x8B1F: return self._gzip_header()
        if kind == 1 or ((a & 255) << 8 | a >> 8) % 31 != 0: raise self._bad("incorrect header check", 16)
        if a & 15 != 8: raise self._bad("unknown compression method", 16)
        if (a >> 4 & 15) + 8 > (self.wbits & 15 if self.wbits & 15 else 15): raise self._bad("invalid window size", 16)
        if a & 0x2000:
            if not self._have(48): return False
            if not self.zdict:
                self.wrong = "Error 2 while decompressing data"
                self.place += 48
                raise error(self.wrong)
            self.place += 16
            d = self._take(32)
            self.wrong = "Error -3 while setting zdict: invalid input data"
            if ((d & 255) << 24 | (d >> 8 & 255) << 16 | (d >> 16 & 255) << 8 | d >> 24) != adler32(self.zdict): raise error(self.wrong)
            self.wrong = ""
            self._dictionary()
        else: self.place += 16
        if self.wbits & 15 == 0 and a >> 4 & 15 < 7: self.small = 256 << (a >> 4 & 15)       # (as large as the header says)
        self.mode = _BLOCK
        return True
    def _gzip_header(self) -> bool:
        i = self.place >> 3
        b, end = self.inp, self.size
        if end - i < 4: return False
        if b[i + 2] != 8: raise self._bad("unknown compression method", 32)
        flags = int(b[i + 3])
        if flags & 0xE0: raise self._bad("unknown header flags set", 32)
        if end - i < 10: return False
        p = i + 10
        if flags & 4:
            if p + 2 > end: return False
            p += 2 + int(bits.u16_at(b, p))
        for flag in [8, 16]:            # the name and a comment, each closed by a 0
            if flags & flag:
                while p < end and b[p] != 0: p += 1
                p += 1
        if flags & 2: p += 2
        if p > end: return False
        if flags & 2 and int(bits.u16_at(b, p - 2)) != _crc32(b, i, p - 2 - i, 0) & 0xFFFF: raise self._bad("header crc mismatch", (p - i) * 8)
        self.place = p * 8
        self.gzip = True
        self.check = 0
        self.mode = _BLOCK
        return True

    # The beginning of a block; False (and nothing used up) when it is not there completely
    def _block(self) -> bool:
        start = self.place
        if not self._have(3): return False
        last, kind = self._take(1) == 1, self._take(2)
        if kind == 0:
            self.place = self.place + 7 & ~7
            if not self._have(32):
                self.place = start
                return False
            n = self._take(16)
            if n != self._take(16) ^ 0xFFFF: raise self._bad("invalid stored block lengths")
            self.stored = n
            self.mode = _STORED
        elif kind == 1:
            n = [u8(8)] * 144 + [u8(9)] * 112 + [u8(7)] * 24 + [u8(8)] * 8 + [u8(5)] * 32
            _make_table(self.lit, n, 0, 288, 0)
            _make_table(self.dist, n, 288, 32, 1)
            self.careful = self.small > 0
            self.mode = _CODES
        elif kind == 2:
            if not self._lengths():
                self.place = start
                return False
            self.mode = _CODES
        else: raise self._bad("invalid block type")
        self.last = last
        return True
    # The codes of a block with its own ones
    def _lengths(self) -> bool:
        if not self._have(14): return False
        n, m, k = self._take(5) + 257, self._take(5) + 1, self._take(4) + 4
        if n > 286 or m > 30: raise self._bad("too many length or distance symbols")
        if not self._have(3 * k): return False
        small = [u8(0)] * 19
        for i in range(k): small[_ORDER[i]] = u8(self._take(3))
        if not _make_table(self.dist, small, 0, 19, 2): raise self._bad("invalid code lengths set")
        all = [u8(0)] * (n + m)
        i = 0
        while i < n + m:
            e = int(self.dist[self._peek(7)])
            s, used = e >> 16, e & 63
            extra = 2 if s == 16 else 3 if s == 17 else 7 if s == 18 else 0
            if not self._have(used + extra): return False
            self.place += used
            if s < 16:
                all[i] = u8(s)
                i += 1
            else:
                if s == 16 and i == 0: raise self._bad("invalid bit length repeat")
                v = all[i - 1] if s == 16 else u8(0)
                more = self._take(extra) + (11 if s == 18 else 3)
                if i + more > n + m: raise self._bad("invalid bit length repeat")
                for _ in range(more):
                    all[i] = v
                    i += 1
        if all[256] == 0: raise self._bad("invalid code -- missing end-of-block")
        if not _make_table(self.lit, all, 0, n, 0): raise self._bad("invalid literal/lengths set")
        if not _make_table(self.dist, all, n, m, 1): raise self._bad("invalid distances set")
        self.careful = False
        if self.small > 0:
            for i in range(m):
                if all[n + i] != 0 and _dist_info(i)[0] + (1 << _dist_info(i)[1]) - 1 > self.small: self.careful = True
        return True

    # The heart: bytes and matches until the block ends (True), or until input or room end. `buf` holds the next `cnt` bits of the input. Behind the
    # end of the input come zeros; when a step has used some of them, went beyond the limit or met an error, everything it did is taken back, and _last_codes does it
    def _codes(self, limit: int) -> bool:
        if self.careful: return self._last_codes(limit)
        lit, dis, inp, end = self.lit, self.dist, self.inp, self.size * 8
        pos, op, stop = self.place >> 3, self.op, 0
        buf = bits.u64_at(inp, pos) >> (self.place & 7)
        cnt = 56 - (self.place & 7)             # (more bits may lie in buf; the same ones are read again)
        pos += 7
        self._grow(min(4 * len(inp), max(limit - op, 0)))
        out = self.out
        room = min(len(out) - 300, limit)
        at, was = self.place, op
        while True:
            used = pos * 8 - cnt
            if used > end or stop != 0 or op >= room:
                if used > end or op > limit or stop > 1:
                    self.op, self.place = was, at
                    return self._last_codes(limit)
                at = used
                if stop != 0 or op >= limit: break
                self.op = op
                self._grow(op)
                out = self.out
                room = min(len(out) - 300, limit)
            at, was = used, op
            buf |= bits.u64_at(inp, pos) << (cnt & 63)
            pos += 63 - cnt >> 3
            cnt |= 56
            e = lit[int(buf & 2047)]
            if e & _LITERAL:
                out[op] = u8(e >> 16 & 255)
                op += 1
                buf >>= e & 63
                cnt -= int(e & 63)
                e = lit[int(buf & 2047)]
                if e & _LITERAL:
                    out[op] = u8(e >> 16 & 255)
                    op += 1
                    buf >>= e & 63
                    cnt -= int(e & 63)
                    e = lit[int(buf & 2047)]
                    if e & _LITERAL:
                        out[op] = u8(e >> 16 & 255)
                        op += 1
                        buf >>= e & 63
                        cnt -= int(e & 63)
                        continue
                buf |= bits.u64_at(inp, pos) << (cnt & 63)
                pos += 63 - cnt >> 3
                cnt |= 56
            if e & _SPECIAL:
                if e & _MORE:
                    buf >>= 11
                    cnt -= 11
                    e = lit[int(e >> 16) + int(buf & (u64(1) << (e >> 8 & 15)) - 1)]
                    if e & _LITERAL:
                        out[op] = u8(e >> 16 & 255)
                        op += 1
                        buf >>= e & 63
                        cnt -= int(e & 63)
                        continue
                if e & (_END | _BAD):
                    cnt -= int(e & 63)
                    stop = 1 if e & _END else 2
                    continue
            n = int(e >> 16) + int((buf & (u64(1) << (e & 63)) - 1) >> (e >> 8 & 15))
            buf >>= e & 63
            cnt -= int(e & 63)
            e = dis[int(buf & 255)]
            if e & _SPECIAL:
                if e & _MORE:
                    buf >>= 8
                    cnt -= 8
                    e = dis[int(e >> 16) + int(buf & (u64(1) << (e >> 8 & 15)) - 1)]
                if e & _BAD:
                    cnt -= int(e & 63)
                    stop = 3
                    continue
            d = int(e >> 16) + int((buf & (u64(1) << (e & 63)) - 1) >> (e >> 8 & 15))
            buf >>= e & 63
            cnt -= int(e & 63)
            if d > op:
                stop = 4
                continue
            _repeat(out, op, d, n)
            op += n
        self.op = op
        self.place = at
        return stop == 1 or self._last_codes(limit)
    # The same, one symbol after the other: each of them counts as soon as its own bits are there, whatever comes behind them. When the output is full,
    # one more is looked at, as zlib does: the block may end there, or the code be wrong
    def _last_codes(self, limit: int) -> bool:
        while self.op <= limit:
            e, n = self._symbol(self.lit, 11)
            if not self._have(n): return False
            start = self.place
            if e & (_END | _BAD):
                self.place += n
                if e & _BAD: raise self._bad(_WRONG[0])
                return True
            if e & _LITERAL:
                if self.op == limit:
                    self.seen = start + n
                    return False
                self._grow(1)
                self.place += n
                self.out[self.op] = u8(e >> 16 & 255)
                self.op += 1
                continue
            more = (e & 63) - (e >> 8 & 15)
            self.place += n
            size = (e >> 16) + self._peek(more)
            short = not self._have(more)
            self.place += more
            e, n = self._symbol(self.dist, 8)
            short = short or not self._have(n)
            if not short:
                self.place += n
                if e & _BAD: raise self._bad(_WRONG[1])
                more = (e & 63) - (e >> 8 & 15)
                short = not self._have(more)
            if short:
                self.place = start
                return False
            d = (e >> 16) + self._peek(more)
            self.place += more
            if self.op == limit:
                self.seen, self.place = self.place, start
                return False
            if d > self.op or self.small and d > self._reach(): raise self._bad(_WRONG[2])
            self._grow(1)
            _repeat(self.out, self.op, d, size)
            self.op += size
        self.seen = self.place              # in the middle of a repetition
        return False
    # How far back a repetition may go when less than 32 KB were promised: over what this call unpacked and the window before it. zlib writes into blocks
    # that CPython gives it, and knows only the window of everything before the present one
    def _reach(self) -> int:
        while self.op - self.base >= self.room:
            self.base += self.room
            self.block += 1
            self.room = _ROOMS[min(self.block, len(_ROOMS) - 1)]
        return self.op - max(self.base - self.small, 0)
    # The entry of the next code, and how many bits the code alone has
    def _symbol(self, table: list[u32], index: int) -> (int, int):
        e = int(table[self._peek(index)])
        n = 0
        if e & _MORE:
            n = index
            e = int(table[(e >> 16) + (self._peek(index + (e >> 8 & 15)) >> index)])
        return e, n + (e & 63 if e & (_LITERAL | _END | _BAD) else e >> 8 & 15)

# The sizes of the blocks for output in CPython
_ROOMS: tuple[int, ...] = (32768, 65536, 262144, 1048576, 4194304, 8388608, 16777216, 16777216, 33554432)
_WRONG = ["invalid literal/length code", "invalid distance code", "invalid distance too far back"]
_NO_LIMIT = 1 << 60

# Everything at once. ("Error -5" also for data that ends too early)
def decompress(data, wbits: int = MAX_WBITS, bufsize: int = DEF_BUF_SIZE) -> bytes:
    if bufsize <= 0: raise ValueError("bufsize must be positive")
    if not _window(wbits): raise error("Error -2 while preparing to decompress data: inconsistent stream state")
    u = _Unpacker(wbits, [])
    u.feed(_bytes(data))
    if not u.run(_NO_LIMIT, bufsize): raise error("Error -5 while decompressing data: incomplete or truncated stream")
    del u.out[u.op:]
    return u.out

class Decompress:
    # What followed after the end of the stream; the input that max_length left over, to be given to the next call; whether the end was reached
    unused_data: bytes
    unconsumed_tail: bytes
    eof: bool
    def __init__(self, wbits: int, zdict: bytes):
        self.unused_data = []
        self.unconsumed_tail = []
        self.eof = False
        self._u = _Unpacker(wbits, zdict)
    # At most max_length bytes of output (0: all there is). What does not fit any more comes with the next call
    def decompress(self, data, max_length: int = 0) -> bytes:
        if max_length < 0: raise ValueError("max_length must be non-negative")
        b = _bytes(data)
        if self.eof:
            self._behind(b)
            return []
        self._u.feed(b)
        return self._run(max_length if max_length > 0 else _NO_LIMIT)
    # The rest of the output, also when the stream is not complete
    def flush(self, length: int = DEF_BUF_SIZE) -> bytes:
        if length <= 0: raise ValueError("length must be greater than zero")
        if self.eof:
            self._behind(self.unconsumed_tail)
            return []
        self._u.feed(self.unconsumed_tail)
        return self._run(_NO_LIMIT, True)
    # `rest`: what is there counts, even if the stream is wrong behind it
    def _run(self, most: int, rest: bool = False) -> bytes:
        u = self._u
        done = False
        try: done = u.run(most)
        except error:
            if u.wrong.startswith("Error -3 while setting"): u.size = u.place + 7 >> 3
            else: self._leave(u.place)
            if not rest:
                u.given = u.op      # what this call unpacked is gone
                raise
            end = min(u.op, u.limit)
            out = u.out[u.given:end]
            u.given = end
            return out
        end = min(u.op, u.limit)
        out = u.out[u.given:end]
        u.given = end
        if done:
            self.eof = True
            self._behind(u.inp[u.place + 7 >> 3:u.size])
        else: self._leave(u.seen)
        # matches reach back 32 KB, older output is forgotten
        old = min(end, u.op - 32768)
        if old > 1 << 17:
            u.sum_up()
            _move(u.out, old, u.out, 0, u.op - old)
            u.op -= old
            u.checked -= old
            u.given -= old
        return out
    # Input behind the end of the stream. In CPython it is an unconsumed tail as well, if there was one before
    def _behind(self, b: bytes):
        self.unused_data = self.unused_data + b
        if self.unconsumed_tail: self.unconsumed_tail = b
    # The input behind this bit has not been looked at
    def _leave(self, place: int):
        u = self._u
        used = min(place + 7 >> 3, u.size)
        self.unconsumed_tail = u.inp[used:u.size]
        u.size = used
    def copy(self) -> Decompress:
        d = Decompress(-15, [])
        d.unused_data, d.unconsumed_tail, d.eof = self.unused_data[:], self.unconsumed_tail[:], self.eof
        a, b = d._u, self._u
        a.wbits, a.zdict, a.inp, a.size, a.place, a.out, a.op, a.given, a.mode, a.gzip = b.wbits, b.zdict, b.inp[:], b.size, b.place, b.out[:], b.op, b.given, b.mode, b.gzip
        a.last, a.stored, a.check, a.checked, a.total, a.lit, a.dist, a.wrong, a.small, a.careful = b.last, b.stored, b.check, b.checked, b.total, b.lit[:], b.dist[:], b.wrong, b.small, b.careful
        return d
def decompressobj(wbits: int = MAX_WBITS, zdict: bytes = []) -> Decompress: return Decompress(wbits, zdict)

# ---------------------------------------------------------------- compressing
# The decisions are those of zlib 1.3, so that the results are the same bytes as Python's. `head` holds, for every hash of three bytes, the last place where
# they were seen, `prev` for every place the one before with the same hash. Along this chain the longest repetition is searched. Tokens come out, bytes or
# (length << 16 | distance); 16383 of them make a block, which gets codes of its own, the fixed ones, or stays as it was, whatever is smallest.

# For each level: from which length on fewer places are tried; which length is good enough to take at once (levels 1 to 3: up to which the places
# inside of a match are entered); which one ends the search; how many places are tried
_LEVELS: tuple[(int, int, int, int), ...] = ((0, 0, 0, 0), (4, 4, 8, 4), (4, 5, 16, 8), (4, 6, 32, 32), (4, 4, 16, 16), (8, 16, 32, 32), (8, 16, 128, 128), (8, 32, 128, 256), (32, 128, 258, 1024), (32, 258, 258, 4096))
_AHEAD = 262            # so many bytes must follow, unless they are the last ones

# The place of three bytes in `head`: 5 bits of each count fully, as in zlib
@inline
def _hash(b: bytes, i: int, step: int, mask: int) -> int:
    x = int(bits.u32_at(b, i))
    return ((x & 255) << 2 * step ^ (x >> 8 & 255) << step ^ x >> 16 & 255) & mask
# How many bytes from i on are the same as those from c on, at most `most`; 8 bytes behind the data must exist
@inline
def _same(b: bytes, c: int, i: int, most: int) -> int:
    n = 0
    while n < most:
        x = bits.u64_at(b, c + n) ^ bits.u64_at(b, i + n)
        if x != 0: return min(n + (bits.lowest(x) >> 3), most)
        n += 8
    return most
# Follows the chain of places in `prev` from c on until one agrees with place i in the four bytes that end a match longer than `best` >= 3 and in the
# first four. The place and the tries that are left; -1 when the next one is not above `limit` or no try is left.
@inline
def _follow(b: bytes, prev: list[i32], mask: int, c: int, i: int, best: int, limit: int, tries: int) -> (int, int):
    first, tail = bits.u32_at(b, i), bits.u32_at(b, i + best - 3)
    while bits.u32_at(b, c + best - 3) != tail or bits.u32_at(b, c) != first:
        c = int(prev[c & mask])
        tries -= 1
        if c <= limit or tries == 0: return -1, 0
    return c, tries
# The longest repetition of the bytes from i on that is longer than `best`, going back from place c; the length and the place, `at` when there is none.
# Places up to `limit` do not count
@inline
def _longest(b: bytes, prev: list[i32], c: int, i: int, end: int, limit: int, best: int, at: int, nice: int, tries: int) -> (int, int):
    most = min(258, end - i)
    if best >= most: return most, at
    mask, good = len(prev) - 1, min(nice, most)
    first = bits.u32_at(b, i)
    while best < 3:
        if (bits.u32_at(b, c) ^ first) & 0xFFFFFF == 0:
            best, at = _same(b, c, i, most), c
            if best >= good: return best, at
        c = int(prev[c & mask])
        tries -= 1
        if c <= limit or tries == 0: return best, at
    while True:
        c, tries = _follow(b, prev, mask, c, i, best, limit, tries)
        if c < 0: return best, at
        n = _same(b, c, i, most)
        if n > best:
            best, at = n, c
            if n >= good: return best, at
        c = int(prev[c & mask])
        tries -= 1
        if c <= limit or tries == 0: return best, at
@inline
def _length_symbol(n: int) -> int:
    if n == 258: return 285
    m = n - 3
    if m < 8: return 257 + m
    k = bits.highest(u64(m))
    return 257 + 4 * (k - 1) + (m >> k - 2 & 3)
@inline
def _dist_symbol(d: int) -> int:        # d: distance - 1
    if d < 4: return d
    k = bits.highest(u64(d))
    return 2 * k + (d >> k - 1 & 1)

class _Packer:
    def __init__(self, level: int, method: int, wbits: int, memLevel: int, strategy: int, zdict: bytes, size: int):
        if level < -1 or level > 9: raise error("Bad compression level")
        if method != DEFLATED or not (8 <= wbits <= 15 or -15 <= wbits <= -9 or 25 <= wbits <= 31) or memLevel < 1 or memLevel > 9 or strategy < 0 or strategy > 4: raise ValueError("Invalid initialization option")
        self.level = 6 if level < 0 else level
        self.wbits = max(wbits, 9) if wbits > 0 else wbits
        self.strategy = strategy
        self.memory = memLevel
        self.window = 1 << (abs(self.wbits) & 15)
        self.step = (memLevel + 9) // 3
        self.ahead = 0 if strategy == Z_HUFFMAN_ONLY else 258 if strategy == Z_RLE else _AHEAD - 1      # so many bytes wait until more come
        self.buf: bytes = [0] * 16              # older data for matches, then the data from `start` to `end`, then 16 zeros
        self.start = 0
        self.end = 0
        self.first = 0                          # where the block begins
        self.kept = 0                           # zlib remembers the data from here on: a block that began before cannot stay as it was
        self.top = 0                            # where the last symbol of a full block begins
        self.nil = 0                            # places up to here are forgotten; the very first one never counts, as in zlib
        self.waiting = 0                        # the last places, up to two, that lacked a third byte to be entered
        search = self.level > 0 and strategy != Z_HUFFMAN_ONLY and strategy != Z_RLE
        self.head: list[i32] = [-1] * (1 << memLevel + 7 if search else 1)
        room = 256
        while room < self.window and room < size: room *= 2
        self.prev: list[i32] = [0] * (room if search else 1)
        self.tokens: list[u32] = [0] * (1 << memLevel + 6)
        self.count = 0
        self.lits = [0] * 286
        self.dists = [0] * 30
        # levels 4 to 9: the match that begins one place before, and whether the byte there is still to be written
        self.length = 2
        self.at = 0
        self.pending = False
        self.out: bytes = [0] * 256
        self.op = 0
        self.bit = u64(0)                       # `cnt` < 8 bits that wait for the rest of their byte
        self.cnt = 0
        self.total = 0
        self.check = 0 if wbits > 15 else 1
        self.flushed = -4
        plain = strategy >= Z_HUFFMAN_ONLY or self.level < 2
        if wbits > 15: self._put_bytes([31, 139, 8, 0, 0, 0, 0, 0, 2 if self.level == 9 else 4 if plain else 0, _OS])
        elif wbits > 0:
            h = self.wbits - 8 << 12 | 0x800 | (0 if plain else 1 if self.level < 6 else 2 if self.level == 6 else 3) << 6 | (32 if zdict else 0)
            h += 31 - h % 31
            self._put_bytes([u8(h >> 8), u8(h & 255)])
            if zdict: self._put_bytes(_big(adler32(zdict)))
        if zdict:
            self.feed(zdict[-self.window:])
            if search:
                for i in range(self.end - 2): self._enter(i)
            self.waiting = min(self.end, 2)
            self.start = self.first = self.end
            self.total, self.check = 0, 0 if wbits > 15 else 1
    def _put_bytes(self, b: bytes):
        self._room(len(b))
        _move(b, 0, self.out, self.op, len(b))
        self.op += len(b)
    def _room(self, n: int):
        if self.op + n + 16 > len(self.out):
            bigger = [u8(0)] * max(self.op + n + 16, 2 * len(self.out))
            _move(self.out, 0, bigger, 0, self.op)
            self.out = bigger
    # n <= 32 bits, the lowest first
    def _put(self, v: int, n: int):
        self.bit |= u64(v) << (self.cnt & 63)
        self.cnt += n
        while self.cnt >= 8:
            self.out[self.op] = u8(self.bit & 255)
            self.op += 1
            self.bit >>= 8
            self.cnt -= 8
    def _align(self):
        if self.cnt > 0: self._put(0, 8 - self.cnt)
    def _enter(self, i: int):
        h = _hash(self.buf, i, self.step, len(self.head) - 1)
        self.prev[i & len(self.prev) - 1] = self.head[h]
        self.head[h] = i32(i)

    def feed(self, data: bytes):
        n = len(data)
        if self.wbits > 15: self.check = _crc32(data, 0, n, self.check)
        elif self.wbits > 0: self.check = _adler32(data, 0, n, self.check)
        self.total += n
        old = min(self.start - 32768, self.first)
        if old > 0 and self.end + n > 1 << 21:
            # the old data goes, all places move down
            _move(self.buf, old, self.buf, 0, self.end - old)
            self.start -= old
            self.end -= old
            self.first -= old
            self.at -= old
            self.kept -= old
            self.nil = max(self.nil - old, -1)
            for t in [self.head, self.prev]:
                for i in range(len(t)): t[i] = i32(max(int(t[i]) - old, -1))
        if len(self.buf) < self.end + n + 16:
            bigger = [u8(0)] * (self.end + n + 16 if self.end == 0 else 2 * (self.end + n) + 16)
            _move(self.buf, 0, bigger, 0, self.end)
            self.buf = bigger
        _move(data, 0, self.buf, self.end, n)
        for i in range(16): self.buf[self.end + n + i] = 0
        self.end += n
        while self.waiting > 0 and self.end - self.start + self.waiting >= 3:
            if len(self.head) > 1: self._enter(self.start - self.waiting)
            self.waiting -= 1

    def pack(self, flush: int):
        if flush == Z_NO_FLUSH and self.level == 0: return
        # a flush without anything new, after the same one, does nothing
        if self.start == self.end and flush != Z_FINISH and flush <= self.flushed:
            self.flushed = flush
            return
        self.flushed = flush
        if self.level == 0:
            if self.start < self.end or flush == Z_FINISH: self._stored(self.start, self.end - self.start, flush == Z_FINISH)
            self.start = self.first = self.end
        else:
            stop = self.end if flush != Z_NO_FLUSH else self.end - self.ahead
            while True:
                if self.strategy == Z_HUFFMAN_ONLY: full = self._only_bytes(stop)
                elif self.strategy == Z_RLE: full = self._runs(stop)
                elif self.level < 4: full = self._fast(stop)
                else: full = self._slow(stop)
                if not full: break
                self._block(False, True)
            self._slide(self.start)
            if flush == Z_NO_FLUSH: return
            if self.pending:
                self.tokens[self.count] = u32(self.buf[self.start - 1])
                self.count += 1
                self.lits[int(self.buf[self.start - 1])] += 1
                self.pending = False
            self.waiting = min(2, self.start - max(self.nil, 0))
            if flush == Z_FINISH or self.count > 0: self._block(flush == Z_FINISH)
        self._room(16)
        if flush == Z_FINISH:
            self._align()
            if self.wbits > 15: self._put_bytes([*_little(self.check), *_little(self.total & 0xFFFFFFFF)])
            elif self.wbits > 0: self._put_bytes(_big(self.check))
        elif flush == Z_PARTIAL_FLUSH: self._put(2, 10)         # an empty block with the fixed codes
        else:                                   # an empty stored block ends at a whole byte
            self._put(0, 3)
            self._align()
            self._put_bytes([0, 0, 255, 255])
            if flush == Z_FULL_FLUSH:           # everything is forgotten, the window begins anew here
                self.nil = self.kept = self.start
                self.waiting = 0
                for i in range(len(self.head)): self.head[i] = -1
    # The finished bytes
    def taken(self) -> bytes:
        del self.out[self.op:]
        r = self.out
        self.out = [0] * 256
        self.op = 0
        return r

    # ---- The searches. They work up to place `stop` and give True when the block is full; its end is then `start`, or one place before
    def _only_bytes(self, stop: int) -> bool:
        b, tokens, i, k = self.buf, self.tokens, self.start, self.count
        n = min(stop - i, len(tokens) - 1 - k)
        for _ in range(n):
            tokens[k] = u32(b[i])
            self.lits[int(b[i])] += 1
            i += 1
            k += 1
        self.start, self.count, self.top = i, k, i - 1
        return k == len(tokens) - 1
    # Only repetitions of the byte before
    def _runs(self, stop: int) -> bool:
        b, tokens, lits, i, k, end = self.buf, self.tokens, self.lits, self.start, self.count, self.end
        while i < stop and k < len(tokens) - 1:
            self.top = i
            n = _same(b, i - 1, i, min(258, end - i)) if i > self.nil else 0
            if n >= 3:
                tokens[k] = u32(n << 16 | 1)
                lits[_length_symbol(n)] += 1
                self.dists[0] += 1
                i += n
            else:
                tokens[k] = u32(b[i])
                lits[int(b[i])] += 1
                i += 1
            k += 1
        self.start, self.count = i, k
        return k == len(tokens) - 1
    # Levels 1 to 3 take the first good repetition
    def _fast(self, stop: int) -> bool:
        good, short, nice, tries = _LEVELS[self.level]
        b, head, prev, tokens, lits, dists = self.buf, self.head, self.prev, self.tokens, self.lits, self.dists
        i, k, end, nil, far, step = self.start, self.count, self.end, self.nil, self.window - _AHEAD, self.step
        most, mask, last, top = len(tokens) - 1, len(prev) - 1, len(head) - 1, i
        while i < stop and k < most:
            n, at, top = 2, 0, i
            if end - i >= 3:
                h = _hash(b, i, step, last)
                c = int(head[h])
                prev[i & mask] = i32(c)
                head[h] = i32(i)
                if c > nil and i - c <= far and (i - c < far or self._counts(i)): n, at = _longest(b, prev, c, i, end, max(nil, i - far), 2, 0, nice, tries)
            if n >= 3:
                tokens[k] = u32(n << 16 | i - at)
                lits[_length_symbol(n)] += 1
                dists[_dist_symbol(i - at - 1)] += 1
                if n <= short and end - i - n >= 3:
                    for j in range(i + 1, i + n):
                        h = _hash(b, j, step, last)
                        prev[j & mask] = head[h]
                        head[h] = i32(j)
                i += n
            else:
                tokens[k] = u32(b[i])
                lits[int(b[i])] += 1
                i += 1
            k += 1
        self.start, self.count, self.top = i, k, top
        return k == most
    # The others look one place further before they take one: perhaps a longer one begins there, then the byte before stays alone
    def _slow(self, stop: int) -> bool:
        good, lazy, nice, tries = _LEVELS[self.level]
        b, head, prev, tokens, lits, dists = self.buf, self.head, self.prev, self.tokens, self.lits, self.dists
        i, k, end, nil, far, step = self.start, self.count, self.end, self.nil, self.window - _AHEAD, self.step
        most, mask, last, filtered = len(tokens) - 1, len(prev) - 1, len(head) - 1, self.strategy == Z_FILTERED
        n, at, pending, top = self.length, self.at, self.pending, i
        while i < stop and k < most:
            c, top = -1, i
            if end - i >= 3:
                h = _hash(b, i, step, last)
                c = int(head[h])
                prev[i & mask] = i32(c)
                head[h] = i32(i)
            old, was = n, at
            n = 2
            if c > nil and old < lazy and i - c <= far and (i - c < far or self._counts(i)):
                n, at = _longest(b, prev, c, i, end, max(nil, i - far), old, at, nice, tries >> 2 if old >= good else tries)
                if n <= 5 and (filtered or n == 3 and i - at > 4096): n = 2
            if old >= 3 and n <= old:
                d = i - 1 - was
                tokens[k] = u32(old << 16 | d)
                k += 1
                lits[_length_symbol(old)] += 1
                dists[_dist_symbol(d - 1)] += 1
                for j in range(i + 1, min(i + old - 1, end - 2)):
                    h = _hash(b, j, step, last)
                    prev[j & mask] = head[h]
                    head[h] = i32(j)
                i += old - 1
                pending = False
                n = 2
            else:
                if pending:
                    tokens[k] = u32(b[i - 1])
                    lits[int(b[i - 1])] += 1
                    k += 1
                pending = True
                i += 1
        self.start, self.count, self.length, self.at, self.pending, self.top = i, k, n, at, pending, top
        return k == most

    # zlib keeps two windows of data. At every symbol, here at place t, it asks for more when no more than `ahead` bytes are left; and when t is far enough
    # then, the first window goes. That also happens when nothing comes any more
    def _slide(self, t: int):
        far = 2 * self.window
        while t - self.kept >= far - self.ahead or t - self.kept >= far - _AHEAD and self.end - t <= self.ahead: self.kept += self.window
    # Does a repetition from place c count at place i, as far away as possible? The place that comes to lie at the very beginning means "none" to zlib
    def _counts(self, i: int) -> bool:
        return self.end - i > self.ahead or i - self.kept < 2 * self.window - _AHEAD or (i - self.kept + _AHEAD) % self.window != 0

    # ---- A block, `full` or ended by a flush
    def _block(self, last: bool, full: bool = False):
        stop = self.start - (1 if self.pending else 0)          # (the byte before `start` belongs to the next one)
        size, lits, dists = stop - self.first, self.lits, self.dists
        lits[256] = 1
        ll, n = _tree(lits, 286, 15)
        dl, m = _tree(dists, 30, 15)
        runs, uses = [*_run_lengths(ll, n), *_run_lengths(dl, m)], [0] * 19
        for r in runs: uses[r & 31] += 1
        cl, _ = _tree(uses, 19, 7)
        k = 19
        while k > 4 and cl[_ORDER[k - 1]] == 0: k -= 1
        extra = 0
        for s in range(8, 28): extra += lits[257 + s] * ((s >> 2) - 1)
        for s in range(4, 30): extra += dists[s] * ((s >> 1) - 1)
        own, fixed = extra + 14 + 3 * k + uses[16] * 2 + uses[17] * 3 + uses[18] * 7, extra
        for s in range(286):
            own += lits[s] * int(ll[s])
            fixed += lits[s] * (8 if s < 144 else 9 if s < 256 else 7 if s < 280 else 8)
        for s in range(30):
            own += dists[s] * int(dl[s])
            fixed += dists[s] * 5
        for s in range(19): own += uses[s] * int(cl[s])
        own, fixed = own + 10 >> 3, fixed + 10 >> 3             # in bytes, with the three bits in front
        least = fixed if fixed <= own or self.strategy == Z_FIXED else own
        self._slide(self.top if full else self.start)
        if size + 4 <= least and self.first >= self.kept: self._stored(self.first, size, last)
        else:
            self._room(least + 32)
            self._put(int(last), 1)
            if fixed == least:
                self._put(1, 2)
                ll = [u8(8)] * 144 + [u8(9)] * 112 + [u8(7)] * 24 + [u8(8)] * 8
                dl = [u8(5)] * 30
            else:
                self._put(2, 2)
                self._put(n - 256, 5)
                self._put(m, 5)
                self._put(k - 4, 4)
                for i in range(k): self._put(int(cl[_ORDER[i]]), 3)
                codes = _make_codes(cl)
                for r in runs:
                    s = r & 31
                    self._put(int(codes[s] & 0xFFFFFF), int(cl[s]))
                    if s >= 16: self._put(r >> 5, 2 if s == 16 else 3 if s == 17 else 7)
            self._write(self.count, ll, dl)
        self.first = stop
        self.count = 0
        for i in range(286): lits[i] = 0
        for i in range(30): dists[i] = 0
    def _stored(self, first: int, size: int, last: bool):
        while True:
            n = min(size, 65535)
            self._room(n + 16)
            self._put(int(last and n == size), 3)
            self._align()
            self._put(n | (n ^ 0xFFFF) << 16, 32)
            _move(self.buf, first, self.out, self.op, n)
            self.op += n
            first += n
            size -= n
            if size == 0: return

    # The tokens with their codes. A code and its length share a number; a code of a length comes together with its extra bits
    def _write(self, count: int, ll: bytes, dl: bytes):
        lit, dist = _make_codes(ll), _make_codes(dl)
        lens = [u32(0)] * 259
        for s in range(29):
            base, extra = _length_info(s)
            c = int(lit[257 + s])
            for x in range(1 << extra):
                if base + x < 258 or s == 28: lens[base + x] = u32((c & 0xFFFFFF | x << (c >> 24)) + ((c >> 24) + extra << 24))
        tokens, out, op, bit, cnt = self.tokens, self.out, self.op, self.bit, self.cnt
        for i in range(count):
            t = tokens[i]
            if t < 256:
                c = lit[int(t)]
                bit |= u64(c & 0xFFFFFF) << (cnt & 63)
                cnt += int(c >> 24)
            else:
                c = lens[int(t >> 16)]
                bit |= u64(c & 0xFFFFFF) << (cnt & 63)
                cnt += int(c >> 24)
                d = int(t & 0xFFFF) - 1
                s = _dist_symbol(d)
                c = dist[s]
                bit |= u64(c & 0xFFFFFF) << (cnt & 63)
                cnt += int(c >> 24)
                e = (s >> 1) - 1 if s >= 4 else 0
                bit |= u64(d & (1 << e) - 1) << (cnt & 63)
                cnt += e
            bits.set_u64(out, op, bit)
            op += cnt >> 3
            bit >>= cnt & 56
            cnt &= 7
        self.op, self.bit, self.cnt = op, bit, cnt
        self._put(int(lit[256] & 0xFFFFFF), int(lit[256] >> 24))
    def copy(self) -> _Packer:
        p = _Packer(self.level, DEFLATED, -15, self.memory, self.strategy, [], 1)
        p.wbits, p.window, p.buf, p.start, p.end, p.first, p.nil, p.waiting = self.wbits, self.window, self.buf[:], self.start, self.end, self.first, self.nil, self.waiting
        p.head, p.prev, p.tokens, p.count, p.lits, p.dists = self.head[:], self.prev[:], self.tokens[:], self.count, self.lits[:], self.dists[:]
        p.length, p.at, p.pending, p.out, p.op, p.bit, p.cnt = self.length, self.at, self.pending, self.out[:], self.op, self.bit, self.cnt
        p.total, p.check, p.flushed, p.kept = self.total, self.check, self.flushed, self.kept
        return p

def _little(x: int) -> bytes: return [u8(x & 255), u8(x >> 8 & 255), u8(x >> 16 & 255), u8(x >> 24 & 255)]
def _big(x: int) -> bytes: return [u8(x >> 24 & 255), u8(x >> 16 & 255), u8(x >> 8 & 255), u8(x & 255)]

# ---------------------------------------------------------------- codes for symbols

# The lengths of the best code (Huffman) with at most `limit` bits for symbols that occur so often, and the largest symbol that has one. At least two symbols get
# a code. Where several codes are equally good it is the one of zlib, which follows from its order of a heap
def _tree(freq: list[int], n: int, limit: int) -> (bytes, int):
    f = freq[:n] + [0] * (n + 1)
    dad, length, depth, heap = [0] * (2 * n + 2), [0] * (2 * n + 2), [0] * (2 * n + 2), [0] * (2 * n + 2)
    size, most = 0, -1
    for i in range(n):
        if f[i] > 0:
            size += 1
            heap[size] = i
            most = i
    while size < 2:
        node = 0
        if most < 2:
            most += 1
            node = most
        size += 1
        heap[size] = node
        f[node] = 1
    for k in range(size // 2, 0, -1): _down(f, depth, heap, size, k)
    node, top = n, 2 * n + 1
    while True:
        # the two rarest ones get a common parent
        a = heap[1]
        heap[1] = heap[size]
        size -= 1
        _down(f, depth, heap, size, 1)
        b = heap[1]
        heap[top - 1] = a
        heap[top - 2] = b
        top -= 2
        f[node] = f[a] + f[b]
        depth[node] = max(depth[a], depth[b]) + 1
        dad[a] = dad[b] = node
        heap[1] = node
        node += 1
        _down(f, depth, heap, size, 1)
        if size < 2: break
    top -= 1
    heap[top] = heap[1]
    count, over = [0] * 16, 0
    for h in range(top + 1, 2 * n + 1):
        i = heap[h]
        k = length[dad[i]] + 1
        if k > limit:
            k = limit
            over += 1
        length[i] = k
        if i < n: count[k] += 1
    if over > 0:
        # some would be too long: shorter codes move down to make room, then the rarest symbols get the longest ones
        while over > 0:
            k = limit - 1
            while count[k] == 0: k -= 1
            count[k] -= 1
            count[k + 1] += 2
            count[limit] -= 1
            over -= 2
        h = 2 * n + 1
        for k in range(limit, 0, -1):
            for _ in range(count[k]):
                h -= 1
                while heap[h] >= n: h -= 1
                length[heap[h]] = k
    return [u8(length[i] if f[i] > 0 else 0) for i in range(n)], most
def _down(f: list[int], depth: list[int], heap: list[int], n: int, k: int):
    v, j = heap[k], 2 * k
    while j <= n:
        if j < n and _rarer(f, depth, heap[j + 1], heap[j]): j += 1
        if _rarer(f, depth, v, heap[j]): break
        heap[k] = heap[j]
        k = j
        j *= 2
    heap[k] = v
@inline
def _rarer(f: list[int], depth: list[int], a: int, b: int) -> bool: return f[a] < f[b] or f[a] == f[b] and depth[a] <= depth[b]
# The codes for these lengths, first bit lowest, with the length in the bits from 24 on
def _make_codes(lengths: bytes) -> list[u32]:
    first, code = [0] * 17, 0
    count = [0] * 17
    for n in lengths: count[n] += 1
    count[0] = 0
    for k in range(1, 16):
        code = code + count[k - 1] << 1
        first[k] = code
    out: list[u32] = []
    for n in lengths:
        out.append(u32(0 if n == 0 else _reverse(first[n], int(n)) | int(n) << 24))
        first[n] += 1
    return out
# The code lengths of the symbols 0 ... most as symbols 0..15, 16 (3 to 6 times the one before), 17 and 18 (3 to 10, 11 to 138 zeros); extra bits from bit 5 on
def _run_lengths(all: bytes, most: int) -> list[int]:
    runs: list[int] = []
    i, before = 0, -1
    while i <= most:
        v, n = int(all[i]), 1
        limit = 138 if v == 0 else 6 if v == before else 7      # (the first one of a new length is written out)
        while n < limit and i + n <= most and int(all[i + n]) == v: n += 1
        i += n
        if n < (3 if v == 0 or v == before else 4):
            for _ in range(n): runs.append(v)
        elif v != 0:
            if v != before:
                runs.append(v)
                n -= 1
            runs.append(16 | n - 3 << 5)
        elif n <= 10: runs.append(17 | n - 3 << 5)
        else: runs.append(18 | n - 11 << 5)
        before = v
    return runs

# ---------------------------------------------------------------- the functions of the module

def compress(data, level: int = -1, wbits: int = MAX_WBITS) -> bytes:
    b = _bytes(data)
    p = _Packer(level, DEFLATED, wbits, DEF_MEM_LEVEL, Z_DEFAULT_STRATEGY, [], len(b))
    if len(b) < 1 << 28 or level == 0: p.feed(b)
    else:                                   # (a place must fit into 32 bits)
        for i in range(0, len(b), 1 << 24):
            p.feed(b[i:i + (1 << 24)])
            p.pack(Z_NO_FLUSH)
    p.pack(Z_FINISH)
    return p.taken()

class Compress:
    def __init__(self, p: _Packer):
        self._p = p
        self._done = False
    def copy(self) -> Compress:
        if self._done: raise ValueError("Inconsistent stream state")
        return Compress(self._p.copy())
    # Takes data and gives what is ready, often nothing
    def compress(self, data) -> bytes:
        if self._done: raise error("Error -2 while compressing data: inconsistent stream state")
        self._p.feed(_bytes(data))
        self._p.pack(Z_NO_FLUSH)
        return self._p.taken()
    # The rest. After Z_SYNC_FLUSH and Z_FULL_FLUSH the stream goes on, and everything so far can be unpacked
    def flush(self, mode: int = Z_FINISH) -> bytes:
        if self._done: raise error("Error -2 while flushing: inconsistent stream state")
        if mode < 0 or mode > Z_FINISH: raise error("Error -2 while flushing: inconsistent stream state")
        self._p.pack(mode)
        self._done = mode == Z_FINISH
        return self._p.taken()
def compressobj(level: int = -1, method: int = DEFLATED, wbits: int = MAX_WBITS, memLevel: int = DEF_MEM_LEVEL, strategy: int = Z_DEFAULT_STRATEGY, zdict: bytes = []) -> Compress:
    return Compress(_Packer(level, method, wbits, memLevel, strategy, zdict, 1 << 20))
