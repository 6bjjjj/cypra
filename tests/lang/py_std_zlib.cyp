import zlib, random
def lcg(seed, n, m):
    x = seed
    out = []
    for _ in range(n):
        x = (x * 1103515245 + 12345) % 2147483648
        out.append(x // 65536 % m)
    return out
def digest(b): return f"{len(b)} {zlib.crc32(b)}"
text = ("the quick brown fox jumps over the lazy dog. " * 40 + "Cypra is compiled; " * 30).encode()
words = [b"alpha ", b"beta ", b"gamma ", b"delta,", b"x", b"12345", b"\n"]
mixed = bytearray()
for k in lcg(7, 60000, 7): mixed.extend(words[k])
samples = [b"", b"a", b"abc", b"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", text, bytes(mixed), bytes(lcg(3, 100000, 256)), bytes(lcg(5, 150000, 4)), bytes(300000), bytes(lcg(9, 40000, 256)) + bytes(lcg(9, 40000, 256)), bytes(range(256)) * 300]
for i, s in enumerate(samples):
    for level in [-1, 1, 2, 3, 4, 5, 6, 7, 8, 9]:
        c = zlib.compress(s, level)
        print(i, level, digest(c), zlib.decompress(c) == s)
    r = zlib.compress(s, 6, wbits=-15)
    g = zlib.compress(s, 6, wbits=31)
    print(digest(r), zlib.decompress(r, -15) == s, zlib.decompress(g, 31) == s, zlib.decompress(g, 47) == s, zlib.adler32(s))
c = zlib.compressobj(6)
out = b""
for i in range(0, len(mixed), 7777): out += c.compress(bytes(mixed[i:i + 7777]))
out += c.flush(zlib.Z_SYNC_FLUSH)
out += c.compress(b"more and more and more")
out += c.flush()
print(digest(out))
d = zlib.decompressobj()
back = b""
for i in range(0, len(out), 1000): back += d.decompress(out[i:i + 1000])
print(back == bytes(mixed) + b"more and more and more", d.eof, d.unused_data == b"")
d = zlib.decompressobj()
print(d.decompress(zlib.compress(b"xyz") + b"tail") == b"xyz", d.unused_data == b"tail", d.eof)
for bad in [b"", b"x", b"abcdef", zlib.compress(b"hello")[:-3], zlib.compress(b"hello")[:-1] + b"!", b"x\x9c\xff\xff\xff"]:
    try: print(zlib.decompress(bad))
    except zlib.error as e: print("error", e)
