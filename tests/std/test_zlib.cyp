import zlib, random

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def sample(kind: int, n: int, r: random.Random) -> bytes:
    if kind == 0: return [u8(r.randrange(256)) for _ in range(n)]
    if kind == 1: return [u8(97 + r.randrange(4)) for _ in range(n)]
    if kind == 2: return [u8(i * i // 700 & 255) for i in range(n)]
    if kind == 3: return [u8(7)] * n
    out: bytes = []
    while len(out) < n: out.extend(r.choice(["stone ", "grass ", "water, ", "0000000000000000000000", "x"]).encode())
    return out[:n]
def in_thread(b: bytes) -> bytes: return zlib.decompress(zlib.compress(b))

test "checksums":
    assert zlib.crc32(b"123456789") == 0xCBF43926 and zlib.adler32(b"Wikipedia") == 0x11E60398 and zlib.crc32("") == 0 and zlib.adler32("") == 1
    b = sample(0, 100000, random.Random(1))
    for k in [0, 1, 15, 16, 63, 64, 65, 5551, 5552, 5553, 77777]:
        assert zlib.crc32(b[k:], zlib.crc32(b[:k])) == zlib.crc32(b) and zlib.adler32(b[k:], zlib.adler32(b[:k])) == zlib.adler32(b)
    # one byte after the other
    c, a, s = 0, 1, 0
    for x in b[:9000]:
        c = zlib.crc32([x], c)
        a = (a + int(x)) % 65521
        s = (s + a) % 65521
    assert c == zlib.crc32(b[:9000]) and s << 16 | a == zlib.adler32(b[:9000])

test "data that Python has packed":
    # one text as zlib, raw and gzip, and one long enough to have codes of its own
    assert zlib.decompress(b"\x78\xda\xcb\x48\xcd\xc9\xc9\x57\xc8\x40\x27\x01\x68\x03\x08\xb1") == b"hello hello hello hello"
    assert zlib.decompress(b"\xcb\x48\xcd\xc9\xc9\x57\xc8\x40\x27\x01", -15) == b"hello hello hello hello"
    assert zlib.decompress(b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x02\x0a\x4b\x4c\x4a\x06\x00\xc2\x41\x24\x35\x03\x00\x00\x00", 47) == b"abc"
    assert zlib.decompress(b"\x78\x9c\x03\x00\x00\x00\x00\x01") == []
    z = b"\x78\xda\x45\xce\x31\x0e\x80\x30\x0c\x03\xc0\xaf\xe4\x01\x0c\x49\xda\x86\x56\xbc\x86\x01\x75\x03\x89\xf0\x7f\x31\xd9\x5d\x4f\x89\x6d\x95\xfc\x9e\xfb\xda\x44\x65"
    z += b"\xbe\x67\xe6\x21\x06\x31\x88\x43\x2a\xa4\x40\x06\xa4\xf2\x2b\x40\x0d\xe4\x0d\x14\xa0\xc2\xab\x9d\xe1\xcc\xea\xa0\x60\xe1\x00\x75\xae\x32\x65\xa5\xae\xf1\x6b\xbd"
    z += b"\xf3\xf2\x07\x5d\x5e\x45\x7b"
    assert zlib.decompress(z).decode() == "".join([f"{i} stone, {i * i} grass; " for i in range(12)])

test "there and back":
    r = random.Random(3)
    for kind in range(5):
        for n in [0, 1, 2, 3, 4, 100, 257, 258, 259, 5000, 40000, 200000]:
            b = sample(kind, n, r)
            for level in [-1, 0, 1, 3, 6, 9]:
                if level == 9 and n > 40000: continue
                z = zlib.compress(b, level)
                assert zlib.decompress(z) == b
                assert len(z) <= n + n // 1000 + 24
        assert zlib.decompress(zlib.compress(sample(kind, 3000, random.Random(1)), 6, -15), -15) == sample(kind, 3000, random.Random(1))
    assert len(zlib.compress([u8(0)] * 1000000)) < 1100 and zlib.decompress(zlib.compress("Zürich 日本")).decode() == "Zürich 日本"

test "in parts":
    r = random.Random(4)
    b = sample(4, 150000, r) + sample(0, 3000, r) + sample(4, 150000, r)
    c = zlib.compressobj(6)
    z: bytes = []
    for i in range(0, len(b), 7001):
        z.extend(c.compress(b[i:i + 7001]))
        if i % 5 == 0:
            z.extend(c.flush(zlib.Z_SYNC_FLUSH))
            d = zlib.decompressobj()
            assert d.decompress(z) == b[:i + 7001] and not d.eof
    z.extend(c.flush())
    assert zlib.decompress(z) == b and fails(lambda: c.compress(b"x"))[:5] == "error"
    for step in [1, 13, 5000]:
        d = zlib.decompressobj()
        out: bytes = []
        some = z[:3000] if step == 1 else z
        for i in range(0, len(some), step): out.extend(d.decompress(some[i:i + step]))
        assert out == b[:len(out)] and d.eof == (step != 1) and (step == 1 or len(out) == len(b))
    d = zlib.decompressobj()
    out, last = d.decompress(z + b"more", 1000), 0
    while not d.eof:
        part = d.decompress(d.unconsumed_tail, 777)
        assert len(part) <= 777
        out.extend(part)
    assert out == b and d.unused_data == b"more" and d.decompress(b"!") == [] and d.unused_data == b"more!"
    e = zlib.decompressobj()
    head = e.decompress(z[:5000])
    f = e.copy()
    assert head + e.decompress(z[5000:]) == b and head + f.decompress(z[5000:]) == b

test "a dictionary, strategies, a small window":
    words = b"stone grass water sand "
    c = zlib.compressobj(9, zdict=words)
    z = c.compress(b"water stone sand grass") + c.flush()
    assert zlib.decompressobj(zdict=words).decompress(z) == b"water stone sand grass" and "Error 2" in fails(lambda: zlib.decompress(z))
    b = sample(4, 20000, random.Random(5))
    for s in range(5):
        c = zlib.compressobj(6, zlib.DEFLATED, 9 if s == 0 else 15, 8, s)
        z = c.compress(b) + c.flush()
        assert zlib.decompress(z) == b
    assert zlib.decompress(zlib.compress(b, 6, 9), 9) == b

test "damaged data":
    r = random.Random(6)
    b = sample(4, 3000, r)
    good = zlib.compress(b)
    for n in range(0, len(good), 7): assert "incomplete or truncated stream" in fails(lambda: zlib.decompress(good[:n]))
    caught = 0
    for i in range(3000):
        z = good[:]
        for _ in range(1 + i % 3): z[r.randrange(len(z) if i % 2 else 80)] = u8(r.randrange(256))
        try: assert zlib.decompress(z) == b
        except zlib.error: caught += 1
    assert caught > 2900
    for i in range(3000):
        z = sample(0, 1 + i % 90, r)
        try: zlib.decompress(z, -15)
        except zlib.error: caught += 1
    assert fails(lambda: zlib.decompress(b"abc")) == "error('Error -3 while decompressing data: incorrect header check')"
    assert "invalid distance too far back" in fails(lambda: zlib.decompress(b"\x4b\x04\x12\x00", -15)) and fails(lambda: zlib.compress(b"", 10)) == "error('Bad compression level')"
    assert fails(lambda: zlib.decompress(good, 5)) == "error('Error -2 while preparing to decompress data: inconsistent stream state')"

test "in threads":
    b = sample(4, 100000, random.Random(7))
    tasks = [spawn in_thread(b[i:]) for i in range(4)]
    assert [t.join() == b[i:] for i, t in enumerate(tasks)] == [True] * 4 and parallel [len(in_thread(b[i:])) for i in range(8)] == [100000 - i for i in range(8)]
