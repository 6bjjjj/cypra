# Numbers and their bit patterns, for binary file formats and fast kernels.
#
#     bits.f32_from(bits.u32_at(data, 12))      # the float stored at offset 12 of a file
#     bits.append_i32(data, -5)                 # its four bytes at the end
#     bits.f64_bits(1.0) == 0x3FF0000000000000
#
# Everything is little endian. Python does this with struct.pack and unpack; the functions here take one number without a tuple around it.

extern "bits.h" def cyb_f32(x: u32) -> f32 threadsafe
extern "bits.h" def cyb_f64(x: int) -> float threadsafe
extern "bits.h" def cyb_u32(x: f32) -> u32 threadsafe
extern "bits.h" def cyb_i64(x: float) -> int threadsafe
extern "bits.h" def cyb_half(x: u16) -> f32 threadsafe
extern "bits.h" def cyb_word(x: int) -> u64 threadsafe
extern "bits.h" def cyb_int(x: u64) -> int threadsafe
extern "bits.h" def cyb_load16(b: list[u8], i: int) -> u16 threadsafe
extern "bits.h" def cyb_load32(b: list[u8], i: int) -> u32 threadsafe
extern "bits.h" def cyb_load64(b: list[u8], i: int) -> u64 threadsafe
extern "bits.h" def cyb_store16(b: list[u8], i: int, x: u16) threadsafe changes b
extern "bits.h" def cyb_store32(b: list[u8], i: int, x: u32) threadsafe changes b
extern "bits.h" def cyb_store64(b: list[u8], i: int, x: u64) threadsafe changes b
extern "bits.h" def cyb_append(b: list[u8], x: u64, n: int) threadsafe changes b
extern "bits.h" def cyb_low(x: u64) -> int threadsafe
extern "bits.h" def cyb_high(x: u64) -> int threadsafe
extern "bits.h" def cyb_swap(x: u64) -> u64 threadsafe
extern "bits.h" def cyb_mul_high(a: u64, b: u64) -> u64 threadsafe
extern "bits.h" def cyb_load128(b: list[u8], i: int) -> Block threadsafe
extern "bits.h" def cyb_store128(b: list[u8], i: int, x: Block) threadsafe changes b
extern "bits.h" def cyb_xor(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_and(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_or(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_add16(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_add32(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_low8(a: Block) -> Block threadsafe
extern "bits.h" def cyb_high8(a: Block) -> Block threadsafe
extern "bits.h" def cyb_sum8(a: Block) -> Block threadsafe
extern "bits.h" def cyb_add64(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_shift32(a: Block, n: int) -> Block threadsafe
extern "bits.h" def cyb_shift64(a: Block, n: int) -> Block threadsafe
extern "bits.h" def cyb_turn32(a: Block, n: int) -> Block threadsafe
extern "bits.h" def cyb_turn64(a: Block, n: int) -> Block threadsafe
extern "bits.h" def cyb_next32(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_swap32(a: Block) -> Block threadsafe
extern "bits.h" def cyb_swap64(a: Block) -> Block threadsafe
extern "bits.h" def cyb_swap128(a: Block) -> Block threadsafe
extern "bits.h" def cyb_has_sha() -> bool threadsafe
extern "bits.h" def cyb_has_clmul() -> bool threadsafe
extern "bits.h" def cyb_sha256_rounds(x: Block, y: Block, w: Block) -> Block threadsafe
extern "bits.h" def cyb_sha256_words(a: Block, b: Block, c: Block, d: Block) -> Block threadsafe
extern "bits.h" def cyb_sha1_e(before: Block, w: Block) -> Block threadsafe
extern "bits.h" def cyb_sha1_rounds(s: Block, w: Block, kind: int) -> Block threadsafe
extern "bits.h" def cyb_sha1_words(a: Block, b: Block, c: Block, d: Block) -> Block threadsafe
extern "bits.h" def cyb_clmul_low(a: Block, b: Block) -> Block threadsafe
extern "bits.h" def cyb_clmul_high(a: Block, b: Block) -> Block threadsafe

@inline
def f32_from(b: u32) -> f32: return cyb_f32(b)
@inline
def f64_from(b: int) -> float: return cyb_f64(b)
@inline
def f32_bits(x: f32) -> u32: return cyb_u32(x)
@inline
def f64_bits(x: float) -> int: return cyb_i64(x)
# IEEE half precision, and the 16-bit format of machine learning (the upper half of an f32)
@inline
def f16_from(b: u16) -> f32: return cyb_half(b)
@inline
def bf16_from(b: u16) -> f32: return cyb_f32(u32(int(b) << 16))

# ---------------------------------------------------------------- numbers inside of a list[u8]
# The number whose bytes are b[i], b[i + 1] and so on; IndexError when they are not all there. One check and one instruction. A negative i
# counts from the end, as in b[i].

@inline
def _at(b: list[u8], i: int, n: int) -> int: return i if 0 <= i <= len(b) - n else _from_end(b, i, n)
def _from_end(b: list[u8], i: int, n: int) -> int:
    at = i + len(b) if i < 0 else i
    if at < 0 or at > len(b) - n: raise IndexError(f"list index out of range: {n} bytes at index {i}, length {len(b)}")
    return at

@inline
def u16_at(b: list[u8], i: int) -> u16: return cyb_load16(b, _at(b, i, 2))
@inline
def i16_at(b: list[u8], i: int) -> int: return (int(cyb_load16(b, _at(b, i, 2))) ^ 0x8000) - 0x8000
@inline
def u32_at(b: list[u8], i: int) -> u32: return cyb_load32(b, _at(b, i, 4))
@inline
def i32_at(b: list[u8], i: int) -> int: return (int(cyb_load32(b, _at(b, i, 4))) ^ 0x80000000) - 0x80000000
@inline
def u64_at(b: list[u8], i: int) -> u64: return cyb_load64(b, _at(b, i, 8))
# OverflowError for a value beyond 2**63 - 1
@inline
def int_at(b: list[u8], i: int) -> int: return int(u64_at(b, i))
@inline
def f32_at(b: list[u8], i: int) -> f32: return cyb_f32(u32_at(b, i))
@inline
def f64_at(b: list[u8], i: int) -> float: return cyb_f64(cyb_int(u64_at(b, i)))

# Writes the bytes of a number over b[i], b[i + 1]...
@inline
def set_u16(b: list[u8], i: int, x: u16) -> None: cyb_store16(b, _at(b, i, 2), x)
@inline
def set_u32(b: list[u8], i: int, x: u32) -> None: cyb_store32(b, _at(b, i, 4), x)
@inline
def set_i32(b: list[u8], i: int, x: i32) -> None: cyb_store32(b, _at(b, i, 4), u32(int(x) & 0xFFFFFFFF))
@inline
def set_u64(b: list[u8], i: int, x: u64) -> None: cyb_store64(b, _at(b, i, 8), x)
@inline
def set_f32(b: list[u8], i: int, x: f32) -> None: set_u32(b, i, cyb_u32(x))
@inline
def set_f64(b: list[u8], i: int, x: float) -> None: set_u64(b, i, cyb_word(cyb_i64(x)))

# Appends the bytes of a number, in one step
@inline
def _append(b: list[u8], x: u64, n: int) -> None:
    b.reserve(len(b) + 8)
    cyb_append(b, x, n)
@inline
def append_u16(b: list[u8], x: u16) -> None: _append(b, u64(x), 2)
@inline
def append_i16(b: list[u8], x: i16) -> None: _append(b, u64(int(x) & 0xFFFF), 2)
@inline
def append_u32(b: list[u8], x: u32) -> None: _append(b, u64(x), 4)
@inline
def append_i32(b: list[u8], x: i32) -> None: _append(b, u64(int(x) & 0xFFFFFFFF), 4)
@inline
def append_u64(b: list[u8], x: u64) -> None: _append(b, x, 8)
@inline
def append_f32(b: list[u8], x: f32) -> None: _append(b, u64(cyb_u32(x)), 4)
@inline
def append_f64(b: list[u8], x: float) -> None: _append(b, cyb_word(cyb_i64(x)), 8)

# ---------------------------------------------------------------- sets of bits
# A set of up to 64 things fits into one u64, a bit for each: & | ^ ~ work on all of them at once, x.bit_count() is their number, and
#
#     while x:
#         i = bits.lowest(x)               # the smallest number of the set
#         x &= x -% 1                      # takes it out
#
# visits them. Each of these steps is one instruction of the processor.

# The number of the lowest bit that is set; 64 when there is none
@inline
def lowest(x: u64) -> int: return cyb_low(x)
# The number of the highest one; -1 when there is none
@inline
def highest(x: u64) -> int: return cyb_high(x)
# The eight bytes in opposite order: on a board of 8 x 8 bits this turns the first row into the last
@inline
def swap_bytes(x: u64) -> u64: return cyb_swap(x)

# The upper half of the product of two 64-bit numbers, which has 128 bits; a *% b is the lower half. For big numbers, hashes and random numbers:
#     lo = a *% b +% carry
#     hi = bits.mul_high(a, b) +% u64(lo < carry)
@inline
def mul_high(a: u64, b: u64) -> u64: return cyb_mul_high(a, b)

# ---------------------------------------------------------------- sixteen bytes at once
# A Block lies in one register of the processor: sixteen bytes, or four u32, or two u64, of which `lo` holds the first and `hi` the last eight bytes.
# What the functions here compute is the same on every processor. Where the processor has an instruction for it they take that one; nothing has to
# be asked for or selected. has_sha() and has_clmul() tell whether that is so: when it is not, a program may know a better way than step by step.

struct Block:
    lo: u64
    hi: u64
    @inline
    def __xor__(self, o: Block) -> Block: return cyb_xor(self, o)
    @inline
    def __and__(self, o: Block) -> Block: return cyb_and(self, o)
    @inline
    def __or__(self, o: Block) -> Block: return cyb_or(self, o)

# The block whose bytes are b[i] to b[i + 15]
@inline
def block_at(b: list[u8], i: int) -> Block: return cyb_load128(b, _at(b, i, 16))
@inline
def set_block(b: list[u8], i: int, x: Block) -> None: cyb_store128(b, _at(b, i, 16), x)
# Four numbers, the first one in the lowest bytes
@inline
def block_u32(a: u32, b: u32, c: u32, d: u32) -> Block: return Block(u64(a) | u64(b) << 32, u64(c) | u64(d) << 32)
# Eight sums of u16, four of u32, or two of u64, without what is beyond their size
@inline
def add_u16(a: Block, b: Block) -> Block: return cyb_add16(a, b)
@inline
def add_u32(a: Block, b: Block) -> Block: return cyb_add32(a, b)
@inline
def add_u64(a: Block, b: Block) -> Block: return cyb_add64(a, b)
# The first eight bytes, or the last eight, as eight u16
@inline
def low_bytes(a: Block) -> Block: return cyb_low8(a)
@inline
def high_bytes(a: Block) -> Block: return cyb_high8(a)
# The sum of the first eight bytes, and that of the last eight
@inline
def sum_bytes(a: Block) -> Block: return cyb_sum8(a)
# Each of the four or two numbers shifted n bits to the right, and turned: what falls out comes in again at the top. n is less than their size
def _count(n: int, size: int) -> Never: raise ValueError(f"numbers of {size} bits cannot be shifted by {n}")
@inline
def shift_u32(a: Block, n: int) -> Block:
    if not 0 <= n < 32: _count(n, 32)
    return cyb_shift32(a, n)
@inline
def shift_u64(a: Block, n: int) -> Block:
    if not 0 <= n < 64: _count(n, 64)
    return cyb_shift64(a, n)
@inline
def turn_u32(a: Block, n: int) -> Block:
    if not 0 <= n < 32: _count(n, 32)
    return cyb_turn32(a, n)
@inline
def turn_u64(a: Block, n: int) -> Block:
    if not 0 <= n < 64: _count(n, 64)
    return cyb_turn64(a, n)
# Four numbers that follow each other from the second of a on: the last three of a and the first of b. (For u64 that is Block(a.hi, b.lo).)
@inline
def next_u32(a: Block, b: Block) -> Block: return cyb_next32(a, b)
# The bytes of each of the four or two numbers in opposite order, and all sixteen
@inline
def swap_u32(a: Block) -> Block: return cyb_swap32(a)
@inline
def swap_u64(a: Block) -> Block: return cyb_swap64(a)
@inline
def swap_block(a: Block) -> Block: return cyb_swap128(a)

# Products without carries, for checksums and codes: the numbers are polynomials whose coefficients are the bits. Of the lower halves of a and b, and of
# the upper halves
@inline
def has_clmul() -> bool: return cyb_has_clmul()
@inline
def clmul_low(a: Block, b: Block) -> Block: return cyb_clmul_low(a, b) if cyb_has_clmul() else _clmul(a.lo, b.lo)
@inline
def clmul_high(a: Block, b: Block) -> Block: return cyb_clmul_high(a, b) if cyb_has_clmul() else _clmul(a.hi, b.hi)
def _clmul(a: u64, b: u64) -> Block:
    lo, hi = u64(0), u64(0)
    for i in range(64):
        if b >> i & 1:
            lo ^= a << i
            if i > 0: hi ^= a >> (64 - i)
    return Block(lo, hi)

# The steps of SHA-256 (FIPS 180-4). The state is kept in two blocks as the instructions want it: x holds f, e, b, a and y holds h, g, d, c.
# Four rounds; w holds the next four words of the message, each with its constant already added
@inline
def has_sha() -> bool: return cyb_has_sha()
@inline
def sha256_rounds(x: Block, y: Block, w: Block) -> (Block, Block):
    if cyb_has_sha():
        z = cyb_sha256_rounds(x, y, w)
        return cyb_sha256_rounds(z, x, Block(w.hi, w.hi)), z
    return _sha256_rounds(x, y, w)
# The four words of the message that follow the sixteen in a, b, c and d
@inline
def sha256_words(a: Block, b: Block, c: Block, d: Block) -> Block: return cyb_sha256_words(a, b, c, d) if cyb_has_sha() else _sha256_words(a, b, c, d)
# The number i of the four in a block
def _u32(b: Block, i: int) -> u32: return u32((b.lo if i < 2 else b.hi) >> 32 * (i & 1) & 0xFFFFFFFF)
def _turn(x: u32, n: int) -> u32: return x >> n | x << (32 - n)
def _sha256_rounds(x: Block, y: Block, w: Block) -> (Block, Block):
    f, e, b, a = _u32(x, 0), _u32(x, 1), _u32(x, 2), _u32(x, 3)
    h, g, d, c = _u32(y, 0), _u32(y, 1), _u32(y, 2), _u32(y, 3)
    for i in range(4):
        t = h +% (_turn(e, 6) ^ _turn(e, 11) ^ _turn(e, 25)) +% (g ^ e & (f ^ g)) +% _u32(w, i)
        u = (_turn(a, 2) ^ _turn(a, 13) ^ _turn(a, 22)) +% (a & b | c & (a | b))
        h, g, f, e, d, c, b, a = g, f, e, d +% t, c, b, a, t +% u
    return block_u32(f, e, b, a), block_u32(h, g, d, c)
# (four at a time; but the last two need the first two)
@inline
def _small1(x: Block) -> Block: return turn_u32(x, 17) ^ turn_u32(x, 19) ^ shift_u32(x, 10)
def _sha256_words(a: Block, b: Block, c: Block, d: Block) -> Block:
    x = next_u32(a, b)
    y = add_u32(add_u32(a, next_u32(c, d)), turn_u32(x, 7) ^ turn_u32(x, 18) ^ shift_u32(x, 3))
    y = add_u32(y, _small1(Block(d.hi, 0)) & Block(~u64(0), 0))
    return add_u32(y, Block(0, _small1(Block(y.lo, 0)).lo))

# The same for SHA-1. The first word, and a in the state, are the highest number of a block: s holds d, c, b, a.
# Four rounds. w: the next four words, e is already added to the first. kind: 0 for the rounds 0 to 19, 1 up to 39, 2 up to 59, 3 up to 79
@inline
def sha1_rounds(s: Block, w: Block, kind: int) -> Block: return cyb_sha1_rounds(s, w, kind) if cyb_has_sha() else _sha1_rounds(s, w, kind)
# Adds e to the first of four words: it is the a of four rounds before, turned by 30 bits
@inline
def sha1_e(before: Block, w: Block) -> Block: return cyb_sha1_e(before, w) if cyb_has_sha() else Block(w.lo, w.hi +% (u64(_turn(_u32(before, 3), 2)) << 32))
@inline
def sha1_words(a: Block, b: Block, c: Block, d: Block) -> Block: return cyb_sha1_words(a, b, c, d) if cyb_has_sha() else _sha1_words(a, b, c, d)
def _sha1_rounds(s: Block, w: Block, kind: int) -> Block:
    d, c, b, a = _u32(s, 0), _u32(s, 1), _u32(s, 2), _u32(s, 3)
    e = u32(0)
    for i in range(4):
        f = (d ^ b & (c ^ d)) +% 0x5a827999 if kind == 0 else (b ^ c ^ d) +% 0x6ed9eba1 if kind == 1 else (b & c | d & (b | c)) +% 0x8f1bbcdc if kind == 2 else (b ^ c ^ d) +% 0xca62c1d6
        t = _turn(a, 27) +% f +% e +% _u32(w, 3 - i)
        e, d, c, b, a = d, c, _turn(b, 2), a, t
    return block_u32(d, c, b, a)
def _sha1_words(a: Block, b: Block, c: Block, d: Block) -> Block:
    w0 = _turn(_u32(d, 2) ^ _u32(c, 3) ^ _u32(a, 1) ^ _u32(a, 3), 31)
    w1 = _turn(_u32(d, 1) ^ _u32(c, 2) ^ _u32(a, 0) ^ _u32(a, 2), 31)
    w2 = _turn(_u32(d, 0) ^ _u32(c, 1) ^ _u32(b, 3) ^ _u32(a, 1), 31)
    w3 = _turn(w0 ^ _u32(c, 0) ^ _u32(b, 2) ^ _u32(a, 0), 31)
    return block_u32(w3, w2, w1, w0)
