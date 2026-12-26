# hashlib: every algorithm with every way to feed it, the options of blake2, shake, passwords, files, and the words of the errors
# (tests/tools/random_library.py -k hashlib asks for many more, for every kind of processor)
import hashlib, hmac, io, os, tempfile, zlib

names = ["md5", "sha1", "sha224", "sha256", "sha384", "sha512", "sha3_224", "sha3_256", "sha3_384", "sha3_512", "blake2b", "blake2s"]
data = bytes([(i * 7919 + (i >> 8)) & 255 for i in range(5000)])

def fold(parts: list[bytes]) -> int:
    c = 0
    for p in parts: c = zlib.crc32(p, c)
    return c
for name in names:
    whole: list[bytes] = []
    for n in list(range(0, 300)) + [511, 512, 513, 1023, 1024, 4999]: whole.append(hashlib.new(name, data[:n]).digest())
    pieces: list[bytes] = []
    for step in [1, 7, 63, 64, 65, 128, 136, 137, 1000]:
        h = hashlib.new(name)
        for i in range(0, 2000, step):
            h.update(data[i:i + step])
            if i % 5 == 0: pieces.append(h.digest())
        g = h.copy()
        g.update(b"more")
        pieces += [h.digest(), g.digest(), h.digest()]
    h = hashlib.new(name)
    h.update(b"")
    print(name, h.name, h.digest_size, h.block_size, fold(whole), fold(pieces), h.hexdigest() == h.digest().hex())
for h in [hashlib.shake_128(data[:100]), hashlib.shake_256(data[:999])]:
    print(h.name, h.digest_size, h.block_size, h.hexdigest(5), fold([h.digest(n) for n in range(0, 700, 9)]))

print(hashlib.blake2b(b"abc", digest_size=20, key=b"a key", salt=b"salt", person=b"person").hexdigest())
print(hashlib.blake2b(b"", key=bytes(range(64)), last_node=True, node_offset=2 ** 40, node_depth=3, inner_size=64, leaf_size=2 ** 32 - 1, fanout=0, depth=255).hexdigest())
print(hashlib.blake2s(b"x" * 64, digest_size=1).hexdigest(), hashlib.blake2s(b"x" * 65, key=b"k", node_offset=2 ** 48 - 1, node_depth=255, inner_size=32).hexdigest())
def error(f):
    try: f()
    except ValueError as e: print("ValueError:", e)
    except OverflowError as e: print("OverflowError:", e)
error(lambda: hashlib.blake2b(digest_size=0))
error(lambda: hashlib.blake2s(digest_size=33))
error(lambda: hashlib.blake2b(key=b"k" * 65))
error(lambda: hashlib.blake2s(person=b"123456789"))
error(lambda: hashlib.blake2b(fanout=256))
error(lambda: hashlib.blake2b(depth=0))
try: hashlib.blake2b(leaf_size=2 ** 32)
except OverflowError: print("OverflowError")         # (CPython has other words for it on Windows)
error(lambda: hashlib.blake2s(node_offset=2 ** 48))
error(lambda: hashlib.blake2b(node_offset=-1))
error(lambda: hashlib.blake2b(inner_size=65))
error(lambda: hashlib.new("sha7"))
error(lambda: hashlib.new("BLAKE2b"))
error(lambda: hashlib.pbkdf2_hmac("sha256", b"p", b"s", 0))
error(lambda: hashlib.pbkdf2_hmac("sha256", b"p", b"s", 1, 0))
print([hashlib.new(n).name for n in ["SHA-256", "sha2-512", "MD5", "SHA3-384", "blake2s256", "Sha1", "sha512_256"]])
print(sorted(hashlib.algorithms_guaranteed), "sha256" in hashlib.algorithms_available, hashlib.md5(b"a", usedforsecurity=False).hexdigest())

for name in names[:10]: print(hashlib.pbkdf2_hmac(name, b"password", b"salt", 3).hex(), hashlib.pbkdf2_hmac(name, b"p" * 200, b"", 1, 7).hex())
print(hashlib.pbkdf2_hmac("sha256", b"password", b"salt" * 9, 1000, 100).hex())
for name in names: print(hmac.new(b"key", b"message", name).hexdigest()[:32], hmac.new(b"k" * 200, b"message", name).hexdigest()[:32])

path = os.path.join(tempfile.mkdtemp(), "f")
with open(path, "wb") as f: f.write(data * 100)
with open(path, "rb") as f: print(hashlib.file_digest(f, "sha256").hexdigest())
with open(path, "rb") as f: print(hashlib.file_digest(f, hashlib.sha1).hexdigest(), hashlib.sha1(data * 100).hexdigest())
print(hashlib.file_digest(io.BytesIO(b"abc"), "md5").hexdigest())
os.remove(path)
os.rmdir(os.path.dirname(path))
print([zlib.crc32(data[i:i + n], i) for i, n in [(0, 0), (1, 63), (2, 64), (3, 65), (0, 80), (5, 127), (0, 4096), (7, 4993)]])
print([zlib.adler32(data[i:i + n], i + 1) for i, n in [(0, 0), (1, 1), (2, 31), (3, 32), (0, 5000)]], zlib.adler32(b"\xff" * 20000), zlib.crc32(b"123456789"))
