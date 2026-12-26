import gzip, zlib, tempfile, os

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"

test "bytes":
    b = [u8(i * i & 63) for i in range(30000)]
    z = gzip.compress(b, 6, mtime=0)
    assert gzip.decompress(z) == b and z[:4] == b"\x1f\x8b\x08\x00" and z == gzip.compress(b, 6, mtime=0) and zlib.decompress(z, 31) == b
    assert gzip.decompress(gzip.compress(b"one") + gzip.compress(b"") + gzip.compress(b"two") + b"\0\0") == b"onetwo" and gzip.decompress([]) == []
    # with a name, a comment, an extra field and a checksum of the header
    assert gzip.decompress(b"\x1f\x8b\x08\x1e\x00\x00\x00\x00\x02\xff\x02\x00ab" + b"n\0c\0" + b"\0\0" + z[10:]) == b

test "damaged data":
    z = gzip.compress(b"hello hello hello")
    assert fails(lambda: gzip.decompress(b"abc")) == "BadGzipFile(\"Not a gzipped file (b'ab')\")" and "EOFError" in fails(lambda: gzip.decompress(z[:-3])) and "EOFError" in fails(lambda: gzip.decompress(z[:5]))
    a, c = z[:], z[:]
    a[len(z) - 1] = 9
    c[len(z) - 6] ^= 1
    assert "Incorrect length" in fails(lambda: gzip.decompress(a)) and "CRC check failed" in fails(lambda: gzip.decompress(c)) and "BadGzipFile" in fails(lambda: gzip.decompress(z + b"xy"))

test "files":
    p = os.path.join(tempfile.gettempdir(), f"cypra_gzip_{os.getpid()}.gz")
    with gzip.open(p, "wt", newline="\n") as f: f.write("one\ntwo\n")
    with gzip.open(p, "ab") as f: f.write(b"three")
    with gzip.open(p, "rt") as f: assert [x for x in f] == ["one\n", "two\n", "three"]
    with gzip.open(p) as f: assert f.readline() == b"one\n" and f.read(3) == b"two" and f.read() == b"\nthree" and f.read() == []
    with open(p, "rb") as f: assert f.read()[10:10 + len(os.path.basename(p)) - 3].decode() == os.path.basename(p)[:-3]
    os.remove(p)
    assert "FileNotFoundError" in fails(lambda: gzip.open(p))
