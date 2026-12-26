# zlib: streams that are cut off, given in pieces, asked for with a limit, or wrong. Every byte that the input decides is given out, not one earlier or
# later, and what is left over is counted as CPython counts it (tests/tools/random_library.py -k zlib asks for many more)
import zlib

text = b"The quick brown fox jumps over the lazy dog. " * 3 + bytes(range(40)) + b"abcabcabcabcabcabcabcabc"

# every place to cut, whole and with flush()
def cuts(level: int, wbits: int):
    c = zlib.compressobj(level, zlib.DEFLATED, wbits)
    z = c.compress(text) + c.flush()
    seen: list[int] = []
    for n in range(len(z) + 1):
        u = zlib.decompressobj(wbits)
        a = u.decompress(z[:n])
        b = u.flush()
        assert text.startswith(a + b)
        seen.append(len(a) * 1000 + len(b) + (500 if u.eof else 0))
    print(level, wbits, len(z), seen)
    seen = []
    u = zlib.decompressobj(wbits)
    for i in range(len(z)): seen.append(len(u.decompress(z[i:i + 1])))
    print(seen, u.eof, len(u.unused_data), len(u.unconsumed_tail))
for level in [1, 6, 9]:
    for wbits in [15, -15, 31]: cuts(level, wbits)

# with a limit: what is left over
z = zlib.compress(text * 4)
for most in [1, 2, 3, 7, 100, 258, 700]:
    u = zlib.decompressobj()
    part = z + b"behind"
    out = b""
    left: list[int] = []
    while part and not u.eof:
        out += u.decompress(part, most)
        part = u.unconsumed_tail
        if len(left) < 25: left.append(len(part))
    print(most, left, out == text * 4, u.eof, u.unused_data, u.unconsumed_tail)
    print(u.decompress(b"more"), u.unused_data, u.unconsumed_tail, u.flush(), u.unused_data)

# errors: the words, and what the object knows afterwards
def wrong(z: bytes, wbits: int, most: int = 0):
    try: print("whole", len(zlib.decompress(z, wbits)))
    except zlib.error as e: print("whole:", e)
    u = zlib.decompressobj(wbits)
    for i in range(0, len(z), 5):
        try: print(len(u.decompress(z[i:i + 5], most)), len(u.unconsumed_tail), end="; ")
        except zlib.error as e: print(e, len(u.unconsumed_tail), end="; ")
    print(len(u.flush()), u.eof, len(u.unused_data), len(u.unconsumed_tail))
z = zlib.compress(text)
wrong(z[:3], 15)
wrong(z[2:9], -15)
wrong(b"\x05\x00", -15)
wrong(b"\x04\x00", -15)
wrong(b"\x07", -15)
wrong(b"\x01\x05\x00\x00\x00", -15)
wrong(b"\x78\x9d" + z[2:], 15)
wrong(b"\x79\x9c" + z[2:], 15)
wrong(z[:-1] + bytes([z[-1] ^ 1]), 15)
wrong(b"\x63\x00\x42\x00", -15)
wrong(b"\x63\x00\x42\x00", -15, 1)
c = zlib.compressobj(6, zlib.DEFLATED, 31)
g = c.compress(text) + c.flush()
wrong(g[:-1] + b"\x07", 31)
wrong(g[:-4], 31)
wrong(g[:2] + b"\x07" + g[3:], 31)
wrong(g[:3] + b"\xe0" + g[4:], 31)
for wbits in [7, 16, 17, 24, 32, 40, 48, -7, -16]:
    try: print(wbits, len(zlib.decompress(g, wbits)))
    except zlib.error as e: print(wbits, e)
    try: print(wbits, len(zlib.decompressobj(wbits).decompress(g)))
    except zlib.error as e: print(wbits, e)
    except ValueError as e: print(wbits, e)

# small windows, and a full flush in the middle: the same bytes as CPython
for wbits in [9, 10, -9, 12]:
    for strategy in [0, 1, 2, 3, 4]:
        c = zlib.compressobj(6, zlib.DEFLATED, wbits, 9, strategy)
        r = b""
        for i in range(12):
            r += c.compress(text * (i % 5 + 1))
            if i % 4 == 1: r += c.flush(zlib.Z_FULL_FLUSH)
            if i % 4 == 3: r += c.flush(zlib.Z_SYNC_FLUSH)
        r += c.flush()
        print(wbits, strategy, len(r), zlib.crc32(r), zlib.crc32(zlib.decompress(r, wbits)))
