# Cryptographic hashes, like Python's hashlib: md5, sha1, sha2, sha3, shake, blake2b and blake2s.
#
#     h = hashlib.sha256(b"abc")
#     h.update(b"def")
#     print(h.hexdigest())
#     print(hashlib.shake_128(b"abc").hexdigest(20), hashlib.blake2b(b"abc", digest_size=16).hexdigest())
#     key = hashlib.pbkdf2_hmac("sha256", b"password", salt, 600000)
#
# Everything is computed by the functions below, on every processor with the same result. Where it has instructions for SHA the module bits uses them.
#
# Differences from Python: all hash objects have the class Hash. In addition there are the short forms *_hex, which accept text (hashed as UTF-8) as well
# as bytes, and file_digest also takes a path. md5 and sha1 are broken: use them only for old file formats and protocols.

import bits
from bits import Block

algorithms_guaranteed = {"md5", "sha1", "sha224", "sha256", "sha384", "sha512", "sha3_224", "sha3_256", "sha3_384", "sha3_512", "shake_128", "shake_256", "blake2b", "blake2s"}
algorithms_available = algorithms_guaranteed | {"sha512_224", "sha512_256"}

# The kinds, which differ in how a hash ends
_MD5 = 0
_SHA1 = 1
_SHA256 = 2         # also sha224
_SHA512 = 3         # also sha384 ...
_SHA3 = 4
_SHAKE = 5
_BLAKE2B = 6
_BLAKE2S = 7

# What works on the whole blocks of `data` from `pos` on, with the state in h or q, and returns the position behind them. blake2 has to know which block is
# the last one: there the bytes up to `end` count, `done` came before them, and `last` says that nothing follows (`node`: not in the tree either).
# Every hash carries the function for its kind, so that a program contains only those that it uses
type _Step = fn(list[u32], list[u64], list[u8], int, int, int, bool, bool) -> int
def _step_md5(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _md5(h, data, pos)
def _step_sha1(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _sha1(h, data, pos)
def _step_sha256(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _sha256(h, data, pos)
def _step_sha512(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _sha512(q, data, pos)
def _step_sha3(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _keccak(q, data, pos, int(h[0]))
def _step_blake2b(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _blake2b(q, data, pos, end, done, ~u64(0) if last else 0, ~u64(0) if node else 0)
def _step_blake2s(h: list[u32], q: list[u64], data: list[u8], pos: int, end: int, done: int, last: bool, node: bool) -> int: return _blake2s(h, data, pos, end, done, ~u32(0) if last else 0, ~u32(0) if node else 0)

class Hash:
    name: str
    digest_size: int
    block_size: int
    _kind: int
    _step: _Step
    _h: list[u32]           # the state of md5, sha1, sha256 and blake2s; for sha3 only the size of a block
    _q: list[u64]           # the state of the others
    _buf: list[u8]          # room for one block: the first _fill bytes wait for more
    _fill: int = 0
    _done: int = 0          # the bytes before them, which are in the state
    _node: bool = False     # blake2: the last node of a tree

    def _blocks(self, data: list[u8], pos: int, end: int) -> int:
        to = self._step(self._h, self._q, data, pos, end, self._done, False, False)
        self._done += to - pos
        return to

    def update(self, data: list[u8]) -> None:
        pos, size, n, fill = 0, self.block_size, len(data), self._fill
        late = self._kind >= _BLAKE2B           # a full block has to wait until something follows
        if fill > 0:
            pos = min(size - fill, n)
            for i in range(pos): self._buf[fill + i] = data[i]
            fill += pos
            self._fill = fill
            if fill < size or late and pos == n: return
            self._blocks(self._buf, 0, size)
            self._fill = 0
        if n - pos >= size: pos = self._blocks(data, pos, n - 1)
        for i in range(n - pos): self._buf[i] = data[pos + i]
        self._fill = n - pos

    # The hash of everything so far; more data may follow. `length`: for shake, how many bytes
    def digest(self, length: int = -1) -> list[u8]:
        k, size, fill = self._kind, self.block_size, self._fill
        if k == _SHAKE:
            if length < 0: raise TypeError("digest() missing required argument 'length' (pos 1)") if length == -1 else ValueError("value must be positive")
        elif length != -1: raise TypeError("HASH.digest() takes no arguments (1 given)")
        b = [u8(0)] * size
        for i in range(fill): b[i] = self._buf[i]
        h, q = self._h[:], self._q[:]
        out = [u8(0)] * (length if k == _SHAKE else self.digest_size)
        if k >= _BLAKE2B: self._step(h, q, b, 0, size, self._done + fill - size, True, self._node)
        elif k >= _SHA3:
            b[fill] = 6 if k == _SHA3 else 31
            b[size - 1] |= 0x80
            self._step(h, q, b, 0, size, 0, False, False)
            if len(out) > size: return self._squeeze(q, out)
        else:
            # a bit that is set, zeros, and the number of bits at the end of a block
            b[fill] = 0x80
            if fill + 1 + (size >> 3) > size:
                self._step(h, q, b, 0, size, 0, False, False)
                for i in range(size): b[i] = 0
            total = u64(self._done + fill) * 8
            bits.set_u64(b, size - 8, total if k == _MD5 else bits.swap_bytes(total))
            self._step(h, q, b, 0, size, 0, False, False)
        # the numbers of the state, those of sha1 and sha2 with the highest byte first
        if _SHA512 <= k <= _BLAKE2B:
            for i in range(0, len(out), 8):
                x = bits.swap_bytes(q[i >> 3]) if k == _SHA512 else q[i >> 3]
                if i + 8 <= len(out): bits.set_u64(out, i, x)
                else:
                    for j in range(i, len(out)): out[j] = u8(x >> 8 * (j - i) & 255)
        else:
            for i in range(0, len(out), 4):
                x = h[i >> 2]
                y = u32(bits.swap_bytes(u64(x)) >> 32) if k == _SHA1 or k == _SHA256 else u32(x)
                if i + 4 <= len(out): bits.set_u32(out, i, y)
                else:
                    for j in range(i, len(out)): out[j] = u8(y >> 8 * (j - i) & 255)
        return out
    # More bytes than one block of the state has
    def _squeeze(self, q: list[u64], out: list[u8]) -> list[u8]:
        size = self.block_size
        zeros = [u8(0)] * size
        for i in range(len(out)):
            k = i % size
            if k == 0 and i > 0: self._step(self._h, q, zeros, 0, size, 0, False, False)
            out[i] = u8(q[k >> 3] >> 8 * (k & 7) & 255)
        return out
    def hexdigest(self, length: int = -1) -> str: return self.digest(length).hex()

    # An independent object with the same state.
    def copy(self) -> Hash:
        return Hash(self.name, self.digest_size, self.block_size, self._kind, self._step, self._h[:], self._q[:], self._buf[:], self._fill, self._done, self._node)
    def __repr__(self) -> str: return f"<{self.name} _hashlib.HASH object @ {hex(id(self))}>"

def _start(name: str, size: int, block: int, kind: int, step: _Step, h: list[u32], q: list[u64], data: list[u8]) -> Hash:
    r = Hash(name, size, block, kind, step, h, q, [0] * block)
    if data: r.update(data)
    return r

def md5(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("md5", 16, 64, _MD5, _step_md5, [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476], [], data)
def sha1(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("sha1", 20, 64, _SHA1, _step_sha1, [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0], [], data)
def sha224(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("sha224", 28, 64, _SHA256, _step_sha256, [0xc1059ed8, 0x367cd507, 0x3070dd17, 0xf70e5939, 0xffc00b31, 0x68581511, 0x64f98fa7, 0xbefa4fa4], [], data)
def sha256(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("sha256", 32, 64, _SHA256, _step_sha256, [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19], [], data)
def sha384(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("sha384", 48, 128, _SHA512, _step_sha512, [], [0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939, 0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4], data)
def sha512(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    return _start("sha512", 64, 128, _SHA512, _step_sha512, [], [0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1, 0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179], data)
def _sha512_224(data: list[u8]) -> Hash:
    return _start("sha512_224", 28, 128, _SHA512, _step_sha512, [], [0x8c3d37c819544da2, 0x73e1996689dcd4d6, 0x1dfab7ae32ff9c82, 0x679dd514582f9fcf, 0x0f6d2b697bd44da8, 0x77e36f7304c48942, 0x3f9d85a86a1d36c8, 0x1112e6ad91d692a1], data)
def _sha512_256(data: list[u8]) -> Hash:
    return _start("sha512_256", 32, 128, _SHA512, _step_sha512, [], [0x22312194fc2bf72c, 0x9f555fa3c84c64c2, 0x2393b86b6f53b151, 0x963877195940eabd, 0x96283ee2a88effe3, 0xbe5e1e2553863992, 0x2b0199fc2c85b8aa, 0x0eb72ddc81c52ca2], data)
def sha3_224(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("sha3_224", 28, 144, _SHA3, _step_sha3, [144], [0] * 25, data)
def sha3_256(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("sha3_256", 32, 136, _SHA3, _step_sha3, [136], [0] * 25, data)
def sha3_384(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("sha3_384", 48, 104, _SHA3, _step_sha3, [104], [0] * 25, data)
def sha3_512(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("sha3_512", 64, 72, _SHA3, _step_sha3, [72], [0] * 25, data)
# digest(n) and hexdigest(n) give as many bytes as are wanted
def shake_128(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("shake_128", 0, 168, _SHAKE, _step_sha3, [168], [0] * 25, data)
def shake_256(data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash: return _start("shake_256", 0, 136, _SHAKE, _step_sha3, [136], [0] * 25, data)

_IV512: tuple[u64, ...] = (0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1, 0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179)
_IV256: tuple[u32, ...] = (0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19)

# The parameters of blake2 as the bytes that go into the first state. `most` is 64 or 32, the bytes of the largest hash
def _parameters(most: int, digest_size: int, key: list[u8], salt: list[u8], person: list[u8], fanout: int, depth: int, leaf_size: int, node_offset: int, node_depth: int, inner_size: int) -> list[u8]:
    if leaf_size < 0 or node_offset < 0: raise ValueError("value must be positive")
    if not 1 <= digest_size <= most: raise ValueError(f"digest_size must be between 1 and {most} bytes")
    if len(salt) > most >> 2: raise ValueError(f"maximum salt length is {most >> 2} bytes")
    if len(person) > most >> 2: raise ValueError(f"maximum person length is {most >> 2} bytes")
    if not 0 <= fanout <= 255: raise ValueError("fanout must be between 0 and 255")
    if not 1 <= depth <= 255: raise ValueError("depth must be between 1 and 255")
    if leaf_size > 0xFFFFFFFF: raise OverflowError("leaf_size is too large")
    if most == 32 and node_offset > 0xFFFFFFFFFFFF: raise OverflowError("node_offset is too large")
    if not 0 <= node_depth <= 255: raise ValueError("node_depth must be between 0 and 255")
    if not 0 <= inner_size <= most: raise ValueError(f"inner_size must be between 0 and is {most}")
    if len(key) > most: raise ValueError(f"maximum key length is {most} bytes")
    p = [u8(0)] * most
    p[0], p[1], p[2], p[3] = u8(digest_size), u8(len(key)), u8(fanout), u8(depth)
    bits.set_u32(p, 4, u32(leaf_size))
    bits.set_u64(p, 8, u64(node_offset))
    k = 16 if most == 64 else 14        # (blake2s has six bytes for the place of the node)
    p[k], p[k + 1] = u8(node_depth), u8(inner_size)
    for i in range(len(salt)): p[most // 2 + i] = salt[i]
    for i in range(len(person)): p[most // 4 * 3 + i] = person[i]
    return p
def blake2b(data: list[u8] = b"", *, digest_size: int = 64, key: list[u8] = b"", salt: list[u8] = b"", person: list[u8] = b"", fanout: int = 1, depth: int = 1, leaf_size: int = 0,
        node_offset: int = 0, node_depth: int = 0, inner_size: int = 0, last_node: bool = False, usedforsecurity: bool = True) -> Hash:
    p = _parameters(64, digest_size, key, salt, person, fanout, depth, leaf_size, node_offset, node_depth, inner_size)
    h = Hash("blake2b", digest_size, 128, _BLAKE2B, _step_blake2b, [], [_IV512[i] ^ bits.u64_at(p, 8 * i) for i in range(8)], [0] * 128)
    return _keyed(h, key, data, last_node)
def blake2s(data: list[u8] = b"", *, digest_size: int = 32, key: list[u8] = b"", salt: list[u8] = b"", person: list[u8] = b"", fanout: int = 1, depth: int = 1, leaf_size: int = 0,
        node_offset: int = 0, node_depth: int = 0, inner_size: int = 0, last_node: bool = False, usedforsecurity: bool = True) -> Hash:
    p = _parameters(32, digest_size, key, salt, person, fanout, depth, leaf_size, node_offset, node_depth, inner_size)
    h = Hash("blake2s", digest_size, 64, _BLAKE2S, _step_blake2s, [_IV256[i] ^ bits.u32_at(p, 4 * i) for i in range(8)], [], [0] * 64)
    return _keyed(h, key, data, last_node)
# The key is the first block
def _keyed(h: Hash, key: list[u8], data: list[u8], last_node: bool) -> Hash:
    h._node = last_node
    if key: h.update(key + [u8(0)] * (h.block_size - len(key)))
    if data: h.update(data)
    return h

# By name: those of Python, and what OpenSSL also calls them
def new(name: str, data: list[u8] = b"", *, usedforsecurity: bool = True) -> Hash:
    match name:
        case "blake2b": return blake2b(data)
        case "blake2s": return blake2s(data)
        case "sha3_224": return sha3_224(data)
        case "sha3_256": return sha3_256(data)
        case "sha3_384": return sha3_384(data)
        case "sha3_512": return sha3_512(data)
        case "shake_128": return shake_128(data)
        case "shake_256": return shake_256(data)
        case "sha512_224": return _sha512_224(data)
        case "sha512_256": return _sha512_256(data)
        case _: pass
    match name.lower():
        case "md5": return md5(data)
        case "sha1" | "sha-1": return sha1(data)
        case "sha224" | "sha-224" | "sha2-224": return sha224(data)
        case "sha256" | "sha-256" | "sha2-256": return sha256(data)
        case "sha384" | "sha-384" | "sha2-384": return sha384(data)
        case "sha512" | "sha-512" | "sha2-512": return sha512(data)
        case "sha512-224" | "sha-512/224" | "sha2-512/224": return _sha512_224(data)
        case "sha512-256" | "sha-512/256" | "sha2-512/256": return _sha512_256(data)
        case "sha3-224": return sha3_224(data)
        case "sha3-256": return sha3_256(data)
        case "sha3-384": return sha3_384(data)
        case "sha3-512": return sha3_512(data)
        case "shake128" | "shake-128": return shake_128(data)
        case "shake256" | "shake-256": return shake_256(data)
        case "blake2b512" | "blake2b-512": return blake2b(data)
        case "blake2s256" | "blake2s-256": return blake2s(data)
        case _: raise ValueError(f"unsupported hash type {name}")

def _bytes(data) -> list[u8]:
    if isinstance(data, str): return data.encode()
    else: return data
# The hexadecimal hash of a text or of bytes.
def md5_hex(data) -> str: return md5(_bytes(data)).hexdigest()
def sha1_hex(data) -> str: return sha1(_bytes(data)).hexdigest()
def sha256_hex(data) -> str: return sha256(_bytes(data)).hexdigest()
def sha512_hex(data) -> str: return sha512(_bytes(data)).hexdigest()

# Hashes a file without loading it as a whole: a path, or a file that was opened for reading bytes
def file_digest(file, digest = "sha256") -> Hash:
    h = _by(digest)
    if isinstance(file, str):
        with open(file, "rb") as f:
            while chunk := f.read(1 << 18): h.update(chunk)
    else:
        while chunk := file.read(1 << 18): h.update(chunk)
    return h
def _by(digest) -> Hash:
    if isinstance(digest, str): return new(digest)
    else: return digest(b"")

# A key from a password (PKCS #5): the hash with a key (see hmac), repeated `iterations` times
def pbkdf2_hmac(hash_name: str, password: list[u8], salt: list[u8], iterations: int, dklen: int? = None) -> list[u8]:
    first = new(hash_name)
    if first._kind == _SHAKE: raise ValueError("unsupported hash type " + hash_name)
    if iterations < 1: raise ValueError("iteration value must be greater than 0.")
    size, block = first.digest_size, first.block_size
    want = size if dklen is None else dklen
    if want < 1: raise ValueError("key length must be greater than 0.")
    key = password
    if len(key) > block: key = new(hash_name, key).digest()
    pad = key + [u8(0)] * (block - len(key))
    inner, outer = first, first.copy()
    inner.update([b ^ 0x36 for b in pad])
    outer.update([b ^ 0x5C for b in pad])
    out: list[u8] = []
    for part in range(1, (want + size - 1) // size + 1):
        h = inner.copy()
        h.update(salt)
        h.update([u8(part >> 24 & 255), u8(part >> 16 & 255), u8(part >> 8 & 255), u8(part & 255)])
        u = _after(outer, h.digest())
        total = u[:]
        for _ in range(iterations - 1):
            u = _after(outer, _after(inner, u))
            for i in range(size): total[i] ^= u[i]
        out.extend(total)
    return out[:want]
def _after(h: Hash, data: list[u8]) -> list[u8]:
    g = h.copy()
    g.update(data)
    return g.digest()

# ---------------------------------------------------------------- compression functions
# Each one takes the state and works on the whole blocks of `data` from `pos` on; the result is the position behind them.

@inline
def _rol(x: u32, n: int) -> u32: return x << n | x >> (32 - n)
@inline
def _ror32(x: u32, n: int) -> u32: return x >> n | x << (32 - n)
@inline
def _ror64(x: u64, n: int) -> u64: return x >> n | x << (64 - n)
@inline
def _rol64(x: u64, n: int) -> u64: return x << n | x >> (64 - n)
@inline
def _le32(d: list[u8], i: int) -> u32: return bits.u32_at(d, i)
@inline
def _be32(d: list[u8], i: int) -> u32: return u32(bits.swap_bytes(u64(bits.u32_at(d, i))) >> 32)

# ---- md5
def _md5_f(a: u32, b: u32, c: u32, d: u32, kw: u32, s: int) -> u32: return b +% _rol(a +% (d ^ b & (c ^ d)) +% kw, s)
def _md5_g(a: u32, b: u32, c: u32, d: u32, kw: u32, s: int) -> u32: return b +% _rol(a +% (b & d) +% (c & ~d) +% kw, s)
def _md5_h(a: u32, b: u32, c: u32, d: u32, kw: u32, s: int) -> u32: return b +% _rol(a +% (b ^ c ^ d) +% kw, s)
def _md5_i(a: u32, b: u32, c: u32, d: u32, kw: u32, s: int) -> u32: return b +% _rol(a +% (c ^ (b | ~d)) +% kw, s)
def _md5(st: list[u32], data: list[u8], pos: int) -> int:
    k: list[u32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391]
    a, b, c, d = st[0], st[1], st[2], st[3]
    w = [u32(0)] * 16
    while pos + 64 <= len(data):
        for i in range(16): w[i] = _le32(data, pos + 4 * i)
        for i in range(0, 16, 4):
            a = _md5_f(a, b, c, d, k[i] +% w[i], 7)
            d = _md5_f(d, a, b, c, k[i + 1] +% w[i + 1], 12)
            c = _md5_f(c, d, a, b, k[i + 2] +% w[i + 2], 17)
            b = _md5_f(b, c, d, a, k[i + 3] +% w[i + 3], 22)
        for i in range(16, 32, 4):
            a = _md5_g(a, b, c, d, k[i] +% w[5 * i + 1 & 15], 5)
            d = _md5_g(d, a, b, c, k[i + 1] +% w[5 * i + 6 & 15], 9)
            c = _md5_g(c, d, a, b, k[i + 2] +% w[5 * i + 11 & 15], 14)
            b = _md5_g(b, c, d, a, k[i + 3] +% w[5 * i + 16 & 15], 20)
        for i in range(32, 48, 4):
            a = _md5_h(a, b, c, d, k[i] +% w[3 * i + 5 & 15], 4)
            d = _md5_h(d, a, b, c, k[i + 1] +% w[3 * i + 8 & 15], 11)
            c = _md5_h(c, d, a, b, k[i + 2] +% w[3 * i + 11 & 15], 16)
            b = _md5_h(b, c, d, a, k[i + 3] +% w[3 * i + 14 & 15], 23)
        for i in range(48, 64, 4):
            a = _md5_i(a, b, c, d, k[i] +% w[7 * i & 15], 6)
            d = _md5_i(d, a, b, c, k[i + 1] +% w[7 * i + 7 & 15], 10)
            c = _md5_i(c, d, a, b, k[i + 2] +% w[7 * i + 14 & 15], 15)
            b = _md5_i(b, c, d, a, k[i + 3] +% w[7 * i + 21 & 15], 21)
        a = a +% st[0]
        b = b +% st[1]
        c = c +% st[2]
        d = d +% st[3]
        st[0], st[1], st[2], st[3] = a, b, c, d
        pos += 64
    return pos

# ---- sha1
def _sha1(st: list[u32], data: list[u8], pos: int) -> int: return _sha1_steps(st, data, pos) if bits.has_sha() else _sha1_plain(st, data, pos)
# With the instructions of the processor for four rounds and for four words of the message, see bits.sha1_rounds
def _sha1_steps(st: list[u32], data: list[u8], pos: int) -> int:
    s, e = bits.block_u32(st[3], st[2], st[1], st[0]), Block(0, u64(st[4]) << 32)       # (e is the highest number, too)
    while pos + 64 <= len(data):
        first, before = s, s
        a, b = bits.swap_block(bits.block_at(data, pos)), bits.swap_block(bits.block_at(data, pos + 16))
        c, d = bits.swap_block(bits.block_at(data, pos + 32)), bits.swap_block(bits.block_at(data, pos + 48))
        for kind in range(4):
            for i in range(5):
                s, before = bits.sha1_rounds(s, bits.add_u32(a, e) if kind == 0 and i == 0 else bits.sha1_e(before, a), kind), s
                a, b, c, d = b, c, d, bits.sha1_words(a, b, c, d)
        s = bits.add_u32(s, first)
        e = bits.sha1_e(before, e)
        pos += 64
    st[0], st[1], st[2], st[3], st[4] = u32(s.hi >> 32), u32(s.hi & 0xFFFFFFFF), u32(s.lo >> 32), u32(s.lo & 0xFFFFFFFF), u32(e.hi >> 32)
    return pos
# One round of sha1 gives the new values of e and b. f is the round function, already with its constant.
def _r1(a: u32, b: u32, e: u32, f: u32, w: u32) -> (u32, u32): return (e +% _rol(a, 5) +% f +% w, _rol(b, 30))
def _ch(b: u32, c: u32, d: u32) -> u32: return (d ^ b & (c ^ d)) +% 0x5a827999
def _px(b: u32, c: u32, d: u32) -> u32: return (b ^ c ^ d) +% 0x6ed9eba1
def _mj(b: u32, c: u32, d: u32) -> u32: return (b & c | d & (b | c)) +% 0x8f1bbcdc
def _py(b: u32, c: u32, d: u32) -> u32: return (b ^ c ^ d) +% 0xca62c1d6
def _w1(w0: u32, w2: u32, w8: u32, w13: u32) -> u32: return _rol(w13 ^ w8 ^ w2 ^ w0, 1)

def _sha1_plain(st: list[u32], data: list[u8], pos: int) -> int:
    a, b, c, d, e = st[0], st[1], st[2], st[3], st[4]
    while pos + 64 <= len(data):
        w0 = _be32(data, pos)
        w1 = _be32(data, pos + 4)
        w2 = _be32(data, pos + 8)
        w3 = _be32(data, pos + 12)
        w4 = _be32(data, pos + 16)
        w5 = _be32(data, pos + 20)
        w6 = _be32(data, pos + 24)
        w7 = _be32(data, pos + 28)
        w8 = _be32(data, pos + 32)
        w9 = _be32(data, pos + 36)
        w10 = _be32(data, pos + 40)
        w11 = _be32(data, pos + 44)
        w12 = _be32(data, pos + 48)
        w13 = _be32(data, pos + 52)
        w14 = _be32(data, pos + 56)
        w15 = _be32(data, pos + 60)
        e, b = _r1(a, b, e, _ch(b, c, d), w0)
        d, a = _r1(e, a, d, _ch(a, b, c), w1)
        c, e = _r1(d, e, c, _ch(e, a, b), w2)
        b, d = _r1(c, d, b, _ch(d, e, a), w3)
        a, c = _r1(b, c, a, _ch(c, d, e), w4)
        e, b = _r1(a, b, e, _ch(b, c, d), w5)
        d, a = _r1(e, a, d, _ch(a, b, c), w6)
        c, e = _r1(d, e, c, _ch(e, a, b), w7)
        b, d = _r1(c, d, b, _ch(d, e, a), w8)
        a, c = _r1(b, c, a, _ch(c, d, e), w9)
        e, b = _r1(a, b, e, _ch(b, c, d), w10)
        d, a = _r1(e, a, d, _ch(a, b, c), w11)
        c, e = _r1(d, e, c, _ch(e, a, b), w12)
        b, d = _r1(c, d, b, _ch(d, e, a), w13)
        a, c = _r1(b, c, a, _ch(c, d, e), w14)
        e, b = _r1(a, b, e, _ch(b, c, d), w15)
        w0 = _w1(w0, w2, w8, w13)
        w1 = _w1(w1, w3, w9, w14)
        w2 = _w1(w2, w4, w10, w15)
        w3 = _w1(w3, w5, w11, w0)
        w4 = _w1(w4, w6, w12, w1)
        w5 = _w1(w5, w7, w13, w2)
        w6 = _w1(w6, w8, w14, w3)
        w7 = _w1(w7, w9, w15, w4)
        w8 = _w1(w8, w10, w0, w5)
        w9 = _w1(w9, w11, w1, w6)
        w10 = _w1(w10, w12, w2, w7)
        w11 = _w1(w11, w13, w3, w8)
        w12 = _w1(w12, w14, w4, w9)
        w13 = _w1(w13, w15, w5, w10)
        w14 = _w1(w14, w0, w6, w11)
        w15 = _w1(w15, w1, w7, w12)
        d, a = _r1(e, a, d, _ch(a, b, c), w0)
        c, e = _r1(d, e, c, _ch(e, a, b), w1)
        b, d = _r1(c, d, b, _ch(d, e, a), w2)
        a, c = _r1(b, c, a, _ch(c, d, e), w3)
        e, b = _r1(a, b, e, _px(b, c, d), w4)
        d, a = _r1(e, a, d, _px(a, b, c), w5)
        c, e = _r1(d, e, c, _px(e, a, b), w6)
        b, d = _r1(c, d, b, _px(d, e, a), w7)
        a, c = _r1(b, c, a, _px(c, d, e), w8)
        e, b = _r1(a, b, e, _px(b, c, d), w9)
        d, a = _r1(e, a, d, _px(a, b, c), w10)
        c, e = _r1(d, e, c, _px(e, a, b), w11)
        b, d = _r1(c, d, b, _px(d, e, a), w12)
        a, c = _r1(b, c, a, _px(c, d, e), w13)
        e, b = _r1(a, b, e, _px(b, c, d), w14)
        d, a = _r1(e, a, d, _px(a, b, c), w15)
        w0 = _w1(w0, w2, w8, w13)
        w1 = _w1(w1, w3, w9, w14)
        w2 = _w1(w2, w4, w10, w15)
        w3 = _w1(w3, w5, w11, w0)
        w4 = _w1(w4, w6, w12, w1)
        w5 = _w1(w5, w7, w13, w2)
        w6 = _w1(w6, w8, w14, w3)
        w7 = _w1(w7, w9, w15, w4)
        w8 = _w1(w8, w10, w0, w5)
        w9 = _w1(w9, w11, w1, w6)
        w10 = _w1(w10, w12, w2, w7)
        w11 = _w1(w11, w13, w3, w8)
        w12 = _w1(w12, w14, w4, w9)
        w13 = _w1(w13, w15, w5, w10)
        w14 = _w1(w14, w0, w6, w11)
        w15 = _w1(w15, w1, w7, w12)
        c, e = _r1(d, e, c, _px(e, a, b), w0)
        b, d = _r1(c, d, b, _px(d, e, a), w1)
        a, c = _r1(b, c, a, _px(c, d, e), w2)
        e, b = _r1(a, b, e, _px(b, c, d), w3)
        d, a = _r1(e, a, d, _px(a, b, c), w4)
        c, e = _r1(d, e, c, _px(e, a, b), w5)
        b, d = _r1(c, d, b, _px(d, e, a), w6)
        a, c = _r1(b, c, a, _px(c, d, e), w7)
        e, b = _r1(a, b, e, _mj(b, c, d), w8)
        d, a = _r1(e, a, d, _mj(a, b, c), w9)
        c, e = _r1(d, e, c, _mj(e, a, b), w10)
        b, d = _r1(c, d, b, _mj(d, e, a), w11)
        a, c = _r1(b, c, a, _mj(c, d, e), w12)
        e, b = _r1(a, b, e, _mj(b, c, d), w13)
        d, a = _r1(e, a, d, _mj(a, b, c), w14)
        c, e = _r1(d, e, c, _mj(e, a, b), w15)
        w0 = _w1(w0, w2, w8, w13)
        w1 = _w1(w1, w3, w9, w14)
        w2 = _w1(w2, w4, w10, w15)
        w3 = _w1(w3, w5, w11, w0)
        w4 = _w1(w4, w6, w12, w1)
        w5 = _w1(w5, w7, w13, w2)
        w6 = _w1(w6, w8, w14, w3)
        w7 = _w1(w7, w9, w15, w4)
        w8 = _w1(w8, w10, w0, w5)
        w9 = _w1(w9, w11, w1, w6)
        w10 = _w1(w10, w12, w2, w7)
        w11 = _w1(w11, w13, w3, w8)
        w12 = _w1(w12, w14, w4, w9)
        w13 = _w1(w13, w15, w5, w10)
        w14 = _w1(w14, w0, w6, w11)
        w15 = _w1(w15, w1, w7, w12)
        b, d = _r1(c, d, b, _mj(d, e, a), w0)
        a, c = _r1(b, c, a, _mj(c, d, e), w1)
        e, b = _r1(a, b, e, _mj(b, c, d), w2)
        d, a = _r1(e, a, d, _mj(a, b, c), w3)
        c, e = _r1(d, e, c, _mj(e, a, b), w4)
        b, d = _r1(c, d, b, _mj(d, e, a), w5)
        a, c = _r1(b, c, a, _mj(c, d, e), w6)
        e, b = _r1(a, b, e, _mj(b, c, d), w7)
        d, a = _r1(e, a, d, _mj(a, b, c), w8)
        c, e = _r1(d, e, c, _mj(e, a, b), w9)
        b, d = _r1(c, d, b, _mj(d, e, a), w10)
        a, c = _r1(b, c, a, _mj(c, d, e), w11)
        e, b = _r1(a, b, e, _py(b, c, d), w12)
        d, a = _r1(e, a, d, _py(a, b, c), w13)
        c, e = _r1(d, e, c, _py(e, a, b), w14)
        b, d = _r1(c, d, b, _py(d, e, a), w15)
        w0 = _w1(w0, w2, w8, w13)
        w1 = _w1(w1, w3, w9, w14)
        w2 = _w1(w2, w4, w10, w15)
        w3 = _w1(w3, w5, w11, w0)
        w4 = _w1(w4, w6, w12, w1)
        w5 = _w1(w5, w7, w13, w2)
        w6 = _w1(w6, w8, w14, w3)
        w7 = _w1(w7, w9, w15, w4)
        w8 = _w1(w8, w10, w0, w5)
        w9 = _w1(w9, w11, w1, w6)
        w10 = _w1(w10, w12, w2, w7)
        w11 = _w1(w11, w13, w3, w8)
        w12 = _w1(w12, w14, w4, w9)
        w13 = _w1(w13, w15, w5, w10)
        w14 = _w1(w14, w0, w6, w11)
        w15 = _w1(w15, w1, w7, w12)
        a, c = _r1(b, c, a, _py(c, d, e), w0)
        e, b = _r1(a, b, e, _py(b, c, d), w1)
        d, a = _r1(e, a, d, _py(a, b, c), w2)
        c, e = _r1(d, e, c, _py(e, a, b), w3)
        b, d = _r1(c, d, b, _py(d, e, a), w4)
        a, c = _r1(b, c, a, _py(c, d, e), w5)
        e, b = _r1(a, b, e, _py(b, c, d), w6)
        d, a = _r1(e, a, d, _py(a, b, c), w7)
        c, e = _r1(d, e, c, _py(e, a, b), w8)
        b, d = _r1(c, d, b, _py(d, e, a), w9)
        a, c = _r1(b, c, a, _py(c, d, e), w10)
        e, b = _r1(a, b, e, _py(b, c, d), w11)
        d, a = _r1(e, a, d, _py(a, b, c), w12)
        c, e = _r1(d, e, c, _py(e, a, b), w13)
        b, d = _r1(c, d, b, _py(d, e, a), w14)
        a, c = _r1(b, c, a, _py(c, d, e), w15)
        a = a +% st[0]
        b = b +% st[1]
        c = c +% st[2]
        d = d +% st[3]
        e = e +% st[4]
        st[0], st[1], st[2], st[3], st[4] = a, b, c, d, e
        pos += 64
    return pos

# One round of sha256 gives the new values of d and h; the variables change roles instead of moving.

# ---- sha224 and sha256
# (in blocks, because they are added to four words at once)
_K256: tuple[Block, ...] = (
    Block(0x71374491428a2f98, 0xe9b5dba5b5c0fbcf), Block(0x59f111f13956c25b, 0xab1c5ed5923f82a4), Block(0x12835b01d807aa98, 0x550c7dc3243185be), Block(0x80deb1fe72be5d74, 0xc19bf1749bdc06a7),
    Block(0xefbe4786e49b69c1, 0x240ca1cc0fc19dc6), Block(0x4a7484aa2de92c6f, 0x76f988da5cb0a9dc), Block(0xa831c66d983e5152, 0xbf597fc7b00327c8), Block(0xd5a79147c6e00bf3, 0x1429296706ca6351),
    Block(0x2e1b213827b70a85, 0x53380d134d2c6dfc), Block(0x766a0abb650a7354, 0x92722c8581c2c92e), Block(0xa81a664ba2bfe8a1, 0xc76c51a3c24b8b70), Block(0xd6990624d192e819, 0x106aa070f40e3585),
    Block(0x1e376c0819a4c116, 0x34b0bcb52748774c), Block(0x4ed8aa4a391c0cb3, 0x682e6ff35b9cca4f), Block(0x78a5636f748f82ee, 0x8cc7020884c87814), Block(0xa4506ceb90befffa, 0xc67178f2bef9a3f7))
def _sha256(st: list[u32], data: list[u8], pos: int) -> int: return _sha256_steps(st, data, pos) if bits.has_sha() else _sha256_plain(st, data, pos)
def _sha256_steps(st: list[u32], data: list[u8], pos: int) -> int:
    x, y = bits.block_u32(st[5], st[4], st[1], st[0]), bits.block_u32(st[7], st[6], st[3], st[2])
    while pos + 64 <= len(data):
        x0, y0 = x, y
        a, b = bits.swap_u32(bits.block_at(data, pos)), bits.swap_u32(bits.block_at(data, pos + 16))
        c, d = bits.swap_u32(bits.block_at(data, pos + 32)), bits.swap_u32(bits.block_at(data, pos + 48))
        for i in range(16):
            x, y = bits.sha256_rounds(x, y, bits.add_u32(a, _K256[i]))
            a, b, c, d = b, c, d, bits.sha256_words(a, b, c, d)
        x, y = bits.add_u32(x, x0), bits.add_u32(y, y0)
        pos += 64
    st[0], st[1], st[4], st[5] = u32(x.hi >> 32), u32(x.hi & 0xFFFFFFFF), u32(x.lo >> 32), u32(x.lo & 0xFFFFFFFF)
    st[2], st[3], st[6], st[7] = u32(y.hi >> 32), u32(y.hi & 0xFFFFFFFF), u32(y.lo >> 32), u32(y.lo & 0xFFFFFFFF)
    return pos
# One round gives the new values of d and h; w is the word of the message with its constant
@inline
def _round32(a: u32, b: u32, c: u32, d: u32, e: u32, f: u32, g: u32, h: u32, w: u32) -> (u32, u32):
    t = h +% w +% (e & f) +% (~e & g) +% (_ror32(e, 6) ^ _ror32(e, 11) ^ _ror32(e, 25))
    return d +% t, t +% (b ^ (a ^ b) & (b ^ c)) +% (_ror32(a, 2) ^ _ror32(a, 13) ^ _ror32(a, 22))
def _sha256_plain(st: list[u32], data: list[u8], pos: int) -> int:
    while pos + 64 <= len(data):
        a, b, c, d, e, f, g, h = st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7]
        w0 = bits.swap_u32(bits.block_at(data, pos + 0))
        w1 = bits.swap_u32(bits.block_at(data, pos + 16))
        w2 = bits.swap_u32(bits.block_at(data, pos + 32))
        w3 = bits.swap_u32(bits.block_at(data, pos + 48))
        for i in range(0, 16, 4):
            k = bits.add_u32(w0, _K256[i + 0])
            d, h = _round32(a, b, c, d, e, f, g, h, u32(k.lo & 0xFFFFFFFF))
            c, g = _round32(h, a, b, c, d, e, f, g, u32(k.lo >> 32))
            b, f = _round32(g, h, a, b, c, d, e, f, u32(k.hi & 0xFFFFFFFF))
            a, e = _round32(f, g, h, a, b, c, d, e, u32(k.hi >> 32))
            w0 = bits._sha256_words(w0, w1, w2, w3)
            k = bits.add_u32(w1, _K256[i + 1])
            h, d = _round32(e, f, g, h, a, b, c, d, u32(k.lo & 0xFFFFFFFF))
            g, c = _round32(d, e, f, g, h, a, b, c, u32(k.lo >> 32))
            f, b = _round32(c, d, e, f, g, h, a, b, u32(k.hi & 0xFFFFFFFF))
            e, a = _round32(b, c, d, e, f, g, h, a, u32(k.hi >> 32))
            w1 = bits._sha256_words(w1, w2, w3, w0)
            k = bits.add_u32(w2, _K256[i + 2])
            d, h = _round32(a, b, c, d, e, f, g, h, u32(k.lo & 0xFFFFFFFF))
            c, g = _round32(h, a, b, c, d, e, f, g, u32(k.lo >> 32))
            b, f = _round32(g, h, a, b, c, d, e, f, u32(k.hi & 0xFFFFFFFF))
            a, e = _round32(f, g, h, a, b, c, d, e, u32(k.hi >> 32))
            w2 = bits._sha256_words(w2, w3, w0, w1)
            k = bits.add_u32(w3, _K256[i + 3])
            h, d = _round32(e, f, g, h, a, b, c, d, u32(k.lo & 0xFFFFFFFF))
            g, c = _round32(d, e, f, g, h, a, b, c, u32(k.lo >> 32))
            f, b = _round32(c, d, e, f, g, h, a, b, u32(k.hi & 0xFFFFFFFF))
            e, a = _round32(b, c, d, e, f, g, h, a, u32(k.hi >> 32))
            w3 = bits._sha256_words(w3, w0, w1, w2)
        st[0], st[1], st[2], st[3] = st[0] +% a, st[1] +% b, st[2] +% c, st[3] +% d
        st[4], st[5], st[6], st[7] = st[4] +% e, st[5] +% f, st[6] +% g, st[7] +% h
        pos += 64
    return pos

# ---- sha384 and sha512
# (in blocks of two, because they are added to two words at once)
_K512: tuple[Block, ...] = (
    Block(0x428a2f98d728ae22, 0x7137449123ef65cd), Block(0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc), Block(0x3956c25bf348b538, 0x59f111f1b605d019), Block(0x923f82a4af194f9b, 0xab1c5ed5da6d8118),
    Block(0xd807aa98a3030242, 0x12835b0145706fbe), Block(0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2), Block(0x72be5d74f27b896f, 0x80deb1fe3b1696b1), Block(0x9bdc06a725c71235, 0xc19bf174cf692694),
    Block(0xe49b69c19ef14ad2, 0xefbe4786384f25e3), Block(0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65), Block(0x2de92c6f592b0275, 0x4a7484aa6ea6e483), Block(0x5cb0a9dcbd41fbd4, 0x76f988da831153b5),
    Block(0x983e5152ee66dfab, 0xa831c66d2db43210), Block(0xb00327c898fb213f, 0xbf597fc7beef0ee4), Block(0xc6e00bf33da88fc2, 0xd5a79147930aa725), Block(0x06ca6351e003826f, 0x142929670a0e6e70),
    Block(0x27b70a8546d22ffc, 0x2e1b21385c26c926), Block(0x4d2c6dfc5ac42aed, 0x53380d139d95b3df), Block(0x650a73548baf63de, 0x766a0abb3c77b2a8), Block(0x81c2c92e47edaee6, 0x92722c851482353b),
    Block(0xa2bfe8a14cf10364, 0xa81a664bbc423001), Block(0xc24b8b70d0f89791, 0xc76c51a30654be30), Block(0xd192e819d6ef5218, 0xd69906245565a910), Block(0xf40e35855771202a, 0x106aa07032bbd1b8),
    Block(0x19a4c116b8d2d0c8, 0x1e376c085141ab53), Block(0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8), Block(0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb), Block(0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3),
    Block(0x748f82ee5defb2fc, 0x78a5636f43172f60), Block(0x84c87814a1f0ab72, 0x8cc702081a6439ec), Block(0x90befffa23631e28, 0xa4506cebde82bde9), Block(0xbef9a3f7b2c67915, 0xc67178f2e372532b),
    Block(0xca273eceea26619c, 0xd186b8c721c0c207), Block(0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178), Block(0x06f067aa72176fba, 0x0a637dc5a2c898a6), Block(0x113f9804bef90dae, 0x1b710b35131c471b),
    Block(0x28db77f523047d84, 0x32caab7b40c72493), Block(0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c), Block(0x4cc5d4becb3e42b6, 0x597f299cfc657e2a), Block(0x5fcb6fab3ad6faec, 0x6c44198c4a475817))
@inline
def _round64(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, w: u64) -> (u64, u64):
    t = h +% w +% (e & f) +% (~e & g) +% (_ror64(e, 14) ^ _ror64(e, 18) ^ _ror64(e, 41))
    return d +% t, t +% (b ^ (a ^ b) & (b ^ c)) +% (_ror64(a, 28) ^ _ror64(a, 34) ^ _ror64(a, 39))
# The two words of the message that follow sixteen others, which lie in blocks of two: a, b ... and o, the last one
@inline
def _words(a: Block, b: Block, i: Block, j: Block, o: Block) -> Block:
    x = Block(a.hi, b.lo)
    y = bits.turn_u64(x, 1) ^ bits.turn_u64(x, 8) ^ bits.shift_u64(x, 7)
    return bits.add_u64(bits.add_u64(bits.add_u64(a, Block(i.hi, j.lo)), y), bits.turn_u64(o, 19) ^ bits.turn_u64(o, 61) ^ bits.shift_u64(o, 6))
# The rounds are a chain of steps that wait for each other, so the processor has time to compute the words of the message beside them, two at a time
def _sha512(st: list[u64], data: list[u8], pos: int) -> int:
    while pos + 128 <= len(data):
        a, b, c, d, e, f, g, h = st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7]
        w0 = bits.swap_u64(bits.block_at(data, pos + 0))
        w1 = bits.swap_u64(bits.block_at(data, pos + 16))
        w2 = bits.swap_u64(bits.block_at(data, pos + 32))
        w3 = bits.swap_u64(bits.block_at(data, pos + 48))
        w4 = bits.swap_u64(bits.block_at(data, pos + 64))
        w5 = bits.swap_u64(bits.block_at(data, pos + 80))
        w6 = bits.swap_u64(bits.block_at(data, pos + 96))
        w7 = bits.swap_u64(bits.block_at(data, pos + 112))
        for i in range(0, 32, 8):
            k = bits.add_u64(w0, _K512[i + 0])
            d, h = _round64(a, b, c, d, e, f, g, h, k.lo)
            c, g = _round64(h, a, b, c, d, e, f, g, k.hi)
            w0 = _words(w0, w1, w4, w5, w7)
            k = bits.add_u64(w1, _K512[i + 1])
            b, f = _round64(g, h, a, b, c, d, e, f, k.lo)
            a, e = _round64(f, g, h, a, b, c, d, e, k.hi)
            w1 = _words(w1, w2, w5, w6, w0)
            k = bits.add_u64(w2, _K512[i + 2])
            h, d = _round64(e, f, g, h, a, b, c, d, k.lo)
            g, c = _round64(d, e, f, g, h, a, b, c, k.hi)
            w2 = _words(w2, w3, w6, w7, w1)
            k = bits.add_u64(w3, _K512[i + 3])
            f, b = _round64(c, d, e, f, g, h, a, b, k.lo)
            e, a = _round64(b, c, d, e, f, g, h, a, k.hi)
            w3 = _words(w3, w4, w7, w0, w2)
            k = bits.add_u64(w4, _K512[i + 4])
            d, h = _round64(a, b, c, d, e, f, g, h, k.lo)
            c, g = _round64(h, a, b, c, d, e, f, g, k.hi)
            w4 = _words(w4, w5, w0, w1, w3)
            k = bits.add_u64(w5, _K512[i + 5])
            b, f = _round64(g, h, a, b, c, d, e, f, k.lo)
            a, e = _round64(f, g, h, a, b, c, d, e, k.hi)
            w5 = _words(w5, w6, w1, w2, w4)
            k = bits.add_u64(w6, _K512[i + 6])
            h, d = _round64(e, f, g, h, a, b, c, d, k.lo)
            g, c = _round64(d, e, f, g, h, a, b, c, k.hi)
            w6 = _words(w6, w7, w2, w3, w5)
            k = bits.add_u64(w7, _K512[i + 7])
            f, b = _round64(c, d, e, f, g, h, a, b, k.lo)
            e, a = _round64(b, c, d, e, f, g, h, a, k.hi)
            w7 = _words(w7, w0, w3, w4, w6)
        k = bits.add_u64(w0, _K512[32])
        d, h = _round64(a, b, c, d, e, f, g, h, k.lo)
        c, g = _round64(h, a, b, c, d, e, f, g, k.hi)
        k = bits.add_u64(w1, _K512[33])
        b, f = _round64(g, h, a, b, c, d, e, f, k.lo)
        a, e = _round64(f, g, h, a, b, c, d, e, k.hi)
        k = bits.add_u64(w2, _K512[34])
        h, d = _round64(e, f, g, h, a, b, c, d, k.lo)
        g, c = _round64(d, e, f, g, h, a, b, c, k.hi)
        k = bits.add_u64(w3, _K512[35])
        f, b = _round64(c, d, e, f, g, h, a, b, k.lo)
        e, a = _round64(b, c, d, e, f, g, h, a, k.hi)
        k = bits.add_u64(w4, _K512[36])
        d, h = _round64(a, b, c, d, e, f, g, h, k.lo)
        c, g = _round64(h, a, b, c, d, e, f, g, k.hi)
        k = bits.add_u64(w5, _K512[37])
        b, f = _round64(g, h, a, b, c, d, e, f, k.lo)
        a, e = _round64(f, g, h, a, b, c, d, e, k.hi)
        k = bits.add_u64(w6, _K512[38])
        h, d = _round64(e, f, g, h, a, b, c, d, k.lo)
        g, c = _round64(d, e, f, g, h, a, b, c, k.hi)
        k = bits.add_u64(w7, _K512[39])
        f, b = _round64(c, d, e, f, g, h, a, b, k.lo)
        e, a = _round64(b, c, d, e, f, g, h, a, k.hi)
        st[0], st[1], st[2], st[3] = st[0] +% a, st[1] +% b, st[2] +% c, st[3] +% d
        st[4], st[5], st[6], st[7] = st[4] +% e, st[5] +% f, st[6] +% g, st[7] +% h
        pos += 128
    return pos

# ---- sha3 and shake: `rate` bytes go into the state of 25 numbers at a time, then come 24 rounds
_ROUNDS: tuple[u64, ...] = (0x1, 0x8082, 0x800000000000808a, 0x8000000080008000, 0x808b, 0x80000001, 0x8000000080008081, 0x8000000000008009, 0x8a, 0x88, 0x80008009, 0x8000000a,
    0x8000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003, 0x8000000000008002, 0x8000000000000080, 0x800a, 0x800000008000000a, 0x8000000080008081, 0x8000000000008080, 0x80000001, 0x8000000080008008)
def _keccak(s: list[u64], data: list[u8], pos: int, rate: int) -> int:
    a0, a1, a2, a3, a4, b0, b1, b2, b3, b4 = s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8], s[9]
    c0, c1, c2, c3, c4, d0, d1, d2, d3, d4 = s[10], s[11], s[12], s[13], s[14], s[15], s[16], s[17], s[18], s[19]
    e0, e1, e2, e3, e4 = s[20], s[21], s[22], s[23], s[24]
    while pos + rate <= len(data):
        a0 ^= bits.u64_at(data, pos)
        a1 ^= bits.u64_at(data, pos + 8)
        a2 ^= bits.u64_at(data, pos + 16)
        a3 ^= bits.u64_at(data, pos + 24)
        a4 ^= bits.u64_at(data, pos + 32)
        b0 ^= bits.u64_at(data, pos + 40)
        b1 ^= bits.u64_at(data, pos + 48)
        b2 ^= bits.u64_at(data, pos + 56)
        b3 ^= bits.u64_at(data, pos + 64)
        if rate >= 104:
            b4 ^= bits.u64_at(data, pos + 72)
            c0 ^= bits.u64_at(data, pos + 80)
            c1 ^= bits.u64_at(data, pos + 88)
            c2 ^= bits.u64_at(data, pos + 96)
        if rate >= 136:
            c3 ^= bits.u64_at(data, pos + 104)
            c4 ^= bits.u64_at(data, pos + 112)
            d0 ^= bits.u64_at(data, pos + 120)
            d1 ^= bits.u64_at(data, pos + 128)
        if rate >= 144:
            d2 ^= bits.u64_at(data, pos + 136)
        if rate >= 168:
            d3 ^= bits.u64_at(data, pos + 144)
            d4 ^= bits.u64_at(data, pos + 152)
            e0 ^= bits.u64_at(data, pos + 160)
        for r in range(24):
            p0, p1, p2, p3, p4 = a0 ^ b0 ^ c0 ^ d0 ^ e0, a1 ^ b1 ^ c1 ^ d1 ^ e1, a2 ^ b2 ^ c2 ^ d2 ^ e2, a3 ^ b3 ^ c3 ^ d3 ^ e3, a4 ^ b4 ^ c4 ^ d4 ^ e4
            q0, q1, q2, q3, q4 = p4 ^ _rol64(p1, 1), p0 ^ _rol64(p2, 1), p1 ^ _rol64(p3, 1), p2 ^ _rol64(p4, 1), p3 ^ _rol64(p0, 1)
            f0, f1, f2, f3, f4 = a0 ^ q0, _rol64(b1 ^ q1, 44), _rol64(c2 ^ q2, 43), _rol64(d3 ^ q3, 21), _rol64(e4 ^ q4, 14)
            g0, g1, g2, g3, g4 = _rol64(a3 ^ q3, 28), _rol64(b4 ^ q4, 20), _rol64(c0 ^ q0, 3), _rol64(d1 ^ q1, 45), _rol64(e2 ^ q2, 61)
            h0, h1, h2, h3, h4 = _rol64(a1 ^ q1, 1), _rol64(b2 ^ q2, 6), _rol64(c3 ^ q3, 25), _rol64(d4 ^ q4, 8), _rol64(e0 ^ q0, 18)
            i0, i1, i2, i3, i4 = _rol64(a4 ^ q4, 27), _rol64(b0 ^ q0, 36), _rol64(c1 ^ q1, 10), _rol64(d2 ^ q2, 15), _rol64(e3 ^ q3, 56)
            j0, j1, j2, j3, j4 = _rol64(a2 ^ q2, 62), _rol64(b3 ^ q3, 55), _rol64(c4 ^ q4, 39), _rol64(d0 ^ q0, 41), _rol64(e1 ^ q1, 2)
            a0, a1, a2, a3, a4 = f0 ^ ~f1 & f2 ^ _ROUNDS[r], f1 ^ ~f2 & f3, f2 ^ ~f3 & f4, f3 ^ ~f4 & f0, f4 ^ ~f0 & f1
            b0, b1, b2, b3, b4 = g0 ^ ~g1 & g2, g1 ^ ~g2 & g3, g2 ^ ~g3 & g4, g3 ^ ~g4 & g0, g4 ^ ~g0 & g1
            c0, c1, c2, c3, c4 = h0 ^ ~h1 & h2, h1 ^ ~h2 & h3, h2 ^ ~h3 & h4, h3 ^ ~h4 & h0, h4 ^ ~h0 & h1
            d0, d1, d2, d3, d4 = i0 ^ ~i1 & i2, i1 ^ ~i2 & i3, i2 ^ ~i3 & i4, i3 ^ ~i4 & i0, i4 ^ ~i0 & i1
            e0, e1, e2, e3, e4 = j0 ^ ~j1 & j2, j1 ^ ~j2 & j3, j2 ^ ~j3 & j4, j3 ^ ~j4 & j0, j4 ^ ~j0 & j1
        pos += rate
    s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8], s[9] = a0, a1, a2, a3, a4, b0, b1, b2, b3, b4
    s[10], s[11], s[12], s[13], s[14], s[15], s[16], s[17], s[18], s[19] = c0, c1, c2, c3, c4, d0, d1, d2, d3, d4
    s[20], s[21], s[22], s[23], s[24] = e0, e1, e2, e3, e4
    return pos


# ---- blake2b and blake2s: ten or twelve rounds, each with the sixteen words of the block in another order
struct _V64:
    v0: u64
    v1: u64
    v2: u64
    v3: u64
    v4: u64
    v5: u64
    v6: u64
    v7: u64
    v8: u64
    v9: u64
    v10: u64
    v11: u64
    v12: u64
    v13: u64
    v14: u64
    v15: u64
@inline
def _g64(a: u64, b: u64, c: u64, d: u64, x: u64, y: u64) -> (u64, u64, u64, u64):
    a = a +% b +% x
    d = _ror64(d ^ a, 32)
    c = c +% d
    b = _ror64(b ^ c, 24)
    a = a +% b +% y
    d = _ror64(d ^ a, 16)
    c = c +% d
    return a, _ror64(b ^ c, 63), c, d
@inline
def _mix64(v: _V64, a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64, j: u64, k: u64, l: u64, m: u64, n: u64, o: u64, p: u64) -> _V64:
    v0, v4, v8, v12 = _g64(v.v0, v.v4, v.v8, v.v12, a, b)
    v1, v5, v9, v13 = _g64(v.v1, v.v5, v.v9, v.v13, c, d)
    v2, v6, v10, v14 = _g64(v.v2, v.v6, v.v10, v.v14, e, f)
    v3, v7, v11, v15 = _g64(v.v3, v.v7, v.v11, v.v15, g, h)
    v0, v5, v10, v15 = _g64(v0, v5, v10, v15, i, j)
    v1, v6, v11, v12 = _g64(v1, v6, v11, v12, k, l)
    v2, v7, v8, v13 = _g64(v2, v7, v8, v13, m, n)
    v3, v4, v9, v14 = _g64(v3, v4, v9, v14, o, p)
    return _V64(v0, v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12, v13, v14, v15)
# The whole blocks up to place `end`. `total`: the bytes before them; `last` and `node`: all bits set for the last block, and for the last node of a tree
def _blake2b(h: list[u64], data: list[u8], pos: int, end: int, total: int, last: u64, node: u64) -> int:
    while pos + 128 <= end:
        total += 128
        m0 = bits.u64_at(data, pos + 0)
        m1 = bits.u64_at(data, pos + 8)
        m2 = bits.u64_at(data, pos + 16)
        m3 = bits.u64_at(data, pos + 24)
        m4 = bits.u64_at(data, pos + 32)
        m5 = bits.u64_at(data, pos + 40)
        m6 = bits.u64_at(data, pos + 48)
        m7 = bits.u64_at(data, pos + 56)
        m8 = bits.u64_at(data, pos + 64)
        m9 = bits.u64_at(data, pos + 72)
        m10 = bits.u64_at(data, pos + 80)
        m11 = bits.u64_at(data, pos + 88)
        m12 = bits.u64_at(data, pos + 96)
        m13 = bits.u64_at(data, pos + 104)
        m14 = bits.u64_at(data, pos + 112)
        m15 = bits.u64_at(data, pos + 120)
        v = _V64(h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], _IV512[0], _IV512[1], _IV512[2], _IV512[3], _IV512[4] ^ u64(total), _IV512[5], _IV512[6] ^ last, _IV512[7] ^ node)
        v = _mix64(v, m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12, m13, m14, m15)
        v = _mix64(v, m14, m10, m4, m8, m9, m15, m13, m6, m1, m12, m0, m2, m11, m7, m5, m3)
        v = _mix64(v, m11, m8, m12, m0, m5, m2, m15, m13, m10, m14, m3, m6, m7, m1, m9, m4)
        v = _mix64(v, m7, m9, m3, m1, m13, m12, m11, m14, m2, m6, m5, m10, m4, m0, m15, m8)
        v = _mix64(v, m9, m0, m5, m7, m2, m4, m10, m15, m14, m1, m11, m12, m6, m8, m3, m13)
        v = _mix64(v, m2, m12, m6, m10, m0, m11, m8, m3, m4, m13, m7, m5, m15, m14, m1, m9)
        v = _mix64(v, m12, m5, m1, m15, m14, m13, m4, m10, m0, m7, m6, m3, m9, m2, m8, m11)
        v = _mix64(v, m13, m11, m7, m14, m12, m1, m3, m9, m5, m0, m15, m4, m8, m6, m2, m10)
        v = _mix64(v, m6, m15, m14, m9, m11, m3, m0, m8, m12, m2, m13, m7, m1, m4, m10, m5)
        v = _mix64(v, m10, m2, m8, m4, m7, m6, m1, m5, m15, m11, m9, m14, m3, m12, m13, m0)
        v = _mix64(v, m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12, m13, m14, m15)
        v = _mix64(v, m14, m10, m4, m8, m9, m15, m13, m6, m1, m12, m0, m2, m11, m7, m5, m3)
        h[0] ^= v.v0 ^ v.v8
        h[1] ^= v.v1 ^ v.v9
        h[2] ^= v.v2 ^ v.v10
        h[3] ^= v.v3 ^ v.v11
        h[4] ^= v.v4 ^ v.v12
        h[5] ^= v.v5 ^ v.v13
        h[6] ^= v.v6 ^ v.v14
        h[7] ^= v.v7 ^ v.v15
        pos += 128
    return pos

struct _V32:
    v0: u32
    v1: u32
    v2: u32
    v3: u32
    v4: u32
    v5: u32
    v6: u32
    v7: u32
    v8: u32
    v9: u32
    v10: u32
    v11: u32
    v12: u32
    v13: u32
    v14: u32
    v15: u32
@inline
def _g32(a: u32, b: u32, c: u32, d: u32, x: u32, y: u32) -> (u32, u32, u32, u32):
    a = a +% b +% x
    d = _ror32(d ^ a, 16)
    c = c +% d
    b = _ror32(b ^ c, 12)
    a = a +% b +% y
    d = _ror32(d ^ a, 8)
    c = c +% d
    return a, _ror32(b ^ c, 7), c, d
@inline
def _mix32(v: _V32, a: u32, b: u32, c: u32, d: u32, e: u32, f: u32, g: u32, h: u32, i: u32, j: u32, k: u32, l: u32, m: u32, n: u32, o: u32, p: u32) -> _V32:
    v0, v4, v8, v12 = _g32(v.v0, v.v4, v.v8, v.v12, a, b)
    v1, v5, v9, v13 = _g32(v.v1, v.v5, v.v9, v.v13, c, d)
    v2, v6, v10, v14 = _g32(v.v2, v.v6, v.v10, v.v14, e, f)
    v3, v7, v11, v15 = _g32(v.v3, v.v7, v.v11, v.v15, g, h)
    v0, v5, v10, v15 = _g32(v0, v5, v10, v15, i, j)
    v1, v6, v11, v12 = _g32(v1, v6, v11, v12, k, l)
    v2, v7, v8, v13 = _g32(v2, v7, v8, v13, m, n)
    v3, v4, v9, v14 = _g32(v3, v4, v9, v14, o, p)
    return _V32(v0, v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12, v13, v14, v15)
# The whole blocks up to place `end`. `total`: the bytes before them; `last` and `node`: all bits set for the last block, and for the last node of a tree
def _blake2s(h: list[u32], data: list[u8], pos: int, end: int, total: int, last: u32, node: u32) -> int:
    while pos + 64 <= end:
        total += 64
        m0 = bits.u32_at(data, pos + 0)
        m1 = bits.u32_at(data, pos + 4)
        m2 = bits.u32_at(data, pos + 8)
        m3 = bits.u32_at(data, pos + 12)
        m4 = bits.u32_at(data, pos + 16)
        m5 = bits.u32_at(data, pos + 20)
        m6 = bits.u32_at(data, pos + 24)
        m7 = bits.u32_at(data, pos + 28)
        m8 = bits.u32_at(data, pos + 32)
        m9 = bits.u32_at(data, pos + 36)
        m10 = bits.u32_at(data, pos + 40)
        m11 = bits.u32_at(data, pos + 44)
        m12 = bits.u32_at(data, pos + 48)
        m13 = bits.u32_at(data, pos + 52)
        m14 = bits.u32_at(data, pos + 56)
        m15 = bits.u32_at(data, pos + 60)
        v = _V32(h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], _IV256[0], _IV256[1], _IV256[2], _IV256[3], _IV256[4] ^ u32(total & 0xFFFFFFFF), _IV256[5] ^ u32(total >> 32), _IV256[6] ^ last, _IV256[7] ^ node)
        v = _mix32(v, m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12, m13, m14, m15)
        v = _mix32(v, m14, m10, m4, m8, m9, m15, m13, m6, m1, m12, m0, m2, m11, m7, m5, m3)
        v = _mix32(v, m11, m8, m12, m0, m5, m2, m15, m13, m10, m14, m3, m6, m7, m1, m9, m4)
        v = _mix32(v, m7, m9, m3, m1, m13, m12, m11, m14, m2, m6, m5, m10, m4, m0, m15, m8)
        v = _mix32(v, m9, m0, m5, m7, m2, m4, m10, m15, m14, m1, m11, m12, m6, m8, m3, m13)
        v = _mix32(v, m2, m12, m6, m10, m0, m11, m8, m3, m4, m13, m7, m5, m15, m14, m1, m9)
        v = _mix32(v, m12, m5, m1, m15, m14, m13, m4, m10, m0, m7, m6, m3, m9, m2, m8, m11)
        v = _mix32(v, m13, m11, m7, m14, m12, m1, m3, m9, m5, m0, m15, m4, m8, m6, m2, m10)
        v = _mix32(v, m6, m15, m14, m9, m11, m3, m0, m8, m12, m2, m13, m7, m1, m4, m10, m5)
        v = _mix32(v, m10, m2, m8, m4, m7, m6, m1, m5, m15, m11, m9, m14, m3, m12, m13, m0)
        h[0] ^= v.v0 ^ v.v8
        h[1] ^= v.v1 ^ v.v9
        h[2] ^= v.v2 ^ v.v10
        h[3] ^= v.v3 ^ v.v11
        h[4] ^= v.v4 ^ v.v12
        h[5] ^= v.v5 ^ v.v13
        h[6] ^= v.v6 ^ v.v14
        h[7] ^= v.v7 ^ v.v15
        pos += 64
    return pos
