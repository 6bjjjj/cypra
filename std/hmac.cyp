# Keyed hashing for message authentication (RFC 2104), like Python's hmac.
#
#     h = hmac.new(key, b"message", "sha256")
#     print(h.hexdigest())
#     ok = hmac.compare_digest(h.digest(), received)
#
# The hash is given by name ("sha256") or as a function (hashlib.sha256). There is no default, as in Python.

import hashlib

class HMAC:
    _inner: hashlib.Hash
    _outer: hashlib.Hash
    @property
    def name(self) -> str: return "hmac-" + self._inner.name
    @property
    def digest_size(self) -> int: return self._inner.digest_size
    @property
    def block_size(self) -> int: return self._inner.block_size
    def update(self, msg: list[u8]): self._inner.update(msg)
    def digest(self) -> list[u8]:
        h = self._outer.copy()
        h.update(self._inner.digest())
        return h.digest()
    def hexdigest(self) -> str:
        h = self._outer.copy()
        h.update(self._inner.digest())
        return h.hexdigest()
    def copy(self) -> HMAC: return HMAC(self._inner.copy(), self._outer.copy())

def _start(h: hashlib.Hash, key: list[u8], msg: list[u8]) -> HMAC:
    outer = h.copy()
    if len(key) > h.block_size:
        k = h.copy()
        k.update(key)
        key = k.digest()
    pad = key + [u8(0)] * (h.block_size - len(key))
    h.update([b ^ 0x36 for b in pad])
    outer.update([b ^ 0x5C for b in pad])
    h.update(msg)
    return HMAC(h, outer)

def new(key: list[u8], msg: list[u8], digestmod) -> HMAC:
    if isinstance(digestmod, str): return _start(hashlib.new(digestmod), key, msg)
    else: return _start(digestmod(b""), key, msg)
def digest(key: list[u8], msg: list[u8], digestmod) -> list[u8]: return new(key, msg, digestmod).digest()

# Compares without revealing through its timing where the first difference is. Works for bytes and for text.
def compare_digest(a, b) -> bool:
    if isinstance(a, str): return _same(a.encode(), b.encode())
    else: return _same(a, b)
def _same(a: list[u8], b: list[u8]) -> bool:
    if len(a) != len(b): return False
    d: u8 = 0
    for i in range(len(a)): d |= a[i] ^ b[i]
    return d == 0
