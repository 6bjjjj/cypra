# one list[u8] for all requests, 8 bytes at once
from bits import lowest
from rng import xs_next
N = 400000                               # BENCH_N
ROOM = 512                               # the longest response has less than 400 bytes

# Up to 8 characters as a number, the first one in the lowest byte: the pieces of the text, and what is put into them at run time
def text(s: str) -> u64:
    x: u64 = 0
    for c in reversed(s): x = x << 8 | u64(ord(c))
    return x
ID, USER, ITEMS, COLON = text('{"id":'), text(',"user":'), text('","items'), text('":')
FIRST, OTHER = text('[{"sku":'), text(',{"sku":')
SKU, QTY, PRICE, VALUE = text('"      "'), text(',"qty":0'), text(',"price"'), text(":")
TOTAL, CLOSE = text('],"total'), text("}")

# Writes the 8 bytes of x from out[p] on. After the test all places are known to be inside, and the C compiler joins the
# assignments to one. What a piece has behind its end, the next piece overwrites.
@inline
def put(out: list[u8], p: int, x: u64) -> None:
    assert 0 <= p <= ROOM - 8
    out[p] = u8(x & 255)
    out[p + 1] = u8(x >> 8 & 255)
    out[p + 2] = u8(x >> 16 & 255)
    out[p + 3] = u8(x >> 24 & 255)
    out[p + 4] = u8(x >> 32 & 255)
    out[p + 5] = u8(x >> 40 & 255)
    out[p + 6] = u8(x >> 48 & 255)
    out[p + 7] = u8(x >> 56)

# The digits of v < 10**8 as text, and their number: divides by 10000, 100 and 10, each time all parts of the number at once
@inline
def digits(v: u64) -> (u64, int):
    x = v // 10000
    x |= (v -% x *% 10000) << 32
    y = (x *% 10486) >> 20 & 0x7F0000007F
    x = (x -% y *% 100) << 16 | y
    y = (x *% 103) >> 10 & 0x000F000F000F000F
    x = (x -% y *% 10) << 8 | y
    skip = lowest(x | 0x0100000000000000) & 56       # 8 times the number of zeros in front
    return ((x | 0x3030303030303030) >> skip, 8 - (skip >> 3))

# A user name of 3..10 letters; one in eight carries a quote or a backslash, which needs a backslash in front
@inline
def put_name(out: list[u8], p: int, seed: u64) -> int:
    r = xs_next(seed)
    end = p + 3 + int(r & 7)
    odd = p + 1 if r >> 8 & 7 == 0 else -1
    while p < end:
        r = xs_next(r)
        if p == odd:
            out[p] = 92
            p += 1
            end += 1
            out[p] = 34 if r & 1 == 0 else 92
        else: out[p] = u8(97 + r % 26)
        p += 1
    return p

# A stock keeping unit in quotes: two letters and four digits
@inline
def sku(seed: u64) -> u64:
    r = xs_next(seed)
    x = r % 26 + 33 << 8 | (r >> 8) % 26 + 33 << 16  # SKU adds 32, a space, to each character
    for i in range(3, 7):
        r = xs_next(r)
        x |= r % 10 + 16 << 8 * i
    return x + SKU

# One request: rendered as it is generated, into the buffer of the last one. Returns the size.
def handle(out: list[u8], seed: u64) -> int:
    r = xs_next(seed)
    n = 1 + int(r & 7)
    x, k = digits((r >> 4) % 1000000)
    put(out, 0, ID | x << 48)
    put(out, 8, x >> 16)
    p = 6 + k
    put(out, p, USER)
    out[p + 8] = 34
    p = put_name(out, p + 9, r >> 8)
    put(out, p, ITEMS)
    put(out, p + 8, COLON)
    p += 10
    total: u64 = 0
    r >>= 16
    start = FIRST
    for _ in range(n):
        r = xs_next(r)
        qty = 1 + (r >> 8) % 5
        price = 100 + (r >> 16) % 99900
        total += qty * price
        put(out, p, start)
        start = OTHER
        put(out, p + 8, sku(r))
        put(out, p + 16, QTY + (qty << 56))
        put(out, p + 24, PRICE)
        x, k = digits(price)             # at most 5, so that the number, the colon and the brace fit into 8 bytes
        put(out, p + 32, VALUE | x << 8 | CLOSE << 8 * k + 8)
        p += 34 + k
    put(out, p, TOTAL)
    put(out, p + 8, COLON)
    x, k = digits(total)                 # at most 7
    put(out, p + 10, x | CLOSE << 8 * k)
    return p + 11 + k

def fnv(data: list[u8], size: int) -> u64:
    h: u64 = 0xcbf29ce484222325
    for i in range(size): h = (h ^ data[i]) *% 0x100000001b3
    return h

def main():
    out = [u8(0)] * ROOM
    seed: u64 = 12345
    h: u64 = 0
    size = 0
    for i in range(N):
        seed = xs_next(seed)
        n = handle(out, seed)
        h ^= fnv(out, n) *% 31 +% u64(i)
        size += n
    print(N)
    print(size)
    print(h)
main()
