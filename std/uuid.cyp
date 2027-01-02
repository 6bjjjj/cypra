# Universally unique identifiers (RFC 9562), like Python's uuid.
#
#     id = uuid.uuid4()                                   # random
#     print(id, id.hex, uuid.UUID("{" + str(id) + "}") == id)
#     uuid.uuid5(uuid.NAMESPACE_DNS, "python.org")        # always the same for the same name
#
# Differences from Python: a UUID is a value (struct) of two 64-bit halves, `hi` and `lo`; there is no `int`, because
# 128 bits do not fit; uuid1 uses a random node instead of the network address.

import hashlib

extern def cys_random_u64() -> int threadsafe
extern def cys_time_now() -> float threadsafe

struct UUID:
    hi: u64
    lo: u64
    # From text, with or without hyphens, braces and "urn:uuid:".
    def __init__(self, text: str):
        t = text.replace("urn:", "").replace("uuid:", "").strip("{}").replace("-", "")
        if len(t) != 32: raise ValueError("badly formed hexadecimal UUID string")
        self.hi = _hex64(t[:16])
        self.lo = _hex64(t[16:])
    @property
    def hex(self) -> str: return f"{self.hi:016x}{self.lo:016x}"
    @property
    def bytes(self) -> list[u8]: return [u8(self.hi >> i & 255) for i in range(56, -1, -8)] + [u8(self.lo >> i & 255) for i in range(56, -1, -8)]
    @property
    def urn(self) -> str: return f"urn:uuid:{self}"
    # 1-8; 0 when the UUID does not follow the RFC.
    @property
    def version(self) -> int: return int(self.hi >> 12 & 15) if self.lo >> 62 == 2 else 0
    # As in Python: for version 7 milliseconds since 1970, otherwise the 60 bits that are steps of 100 ns since 15 October 1582 in version 1
    @property
    def time(self) -> int:
        if self.version == 7: return int(self.hi >> 16)
        return int(self.hi >> 32 | (self.hi >> 16 & 0xFFFF) << 32 | (self.hi & 0xFFF) << 48)
    def __lt__(self, o: UUID) -> bool: return self.hi < o.hi or (self.hi == o.hi and self.lo < o.lo)
    def __str__(self) -> str:
        h = self.hex
        return f"{h[:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:]}"
    def __repr__(self) -> str: return f"UUID('{self}')"

_GREGORIAN = 122_192_928_000_000_000        # 100 ns steps from 1582-10-15 to 1970-01-01

def _hex64(s: str) -> u64:
    r: u64 = 0
    for c in s:
        d = "0123456789abcdef".find(c.lower())
        if d < 0: raise ValueError("badly formed hexadecimal UUID string")
        r = r << 4 | u64(d)
    return r

NAMESPACE_DNS = UUID("6ba7b810-9dad-11d1-80b4-00c04fd430c8")
NAMESPACE_URL = UUID("6ba7b811-9dad-11d1-80b4-00c04fd430c8")
NAMESPACE_OID = UUID("6ba7b812-9dad-11d1-80b4-00c04fd430c8")
NAMESPACE_X500 = UUID("6ba7b814-9dad-11d1-80b4-00c04fd430c8")

def _make(hi: u64, lo: u64, version: int) -> UUID:
    r = NAMESPACE_DNS
    r.hi = hi & ~u64(0xF000) | u64(version) << 12
    r.lo = lo << 2 >> 2 | u64(1) << 63
    return r
def _random() -> u64:
    v = cys_random_u64()
    return u64(v & 0x7FFFFFFFFFFFFFFF) | (u64(1) << 63 if v < 0 else 0)

def from_bytes(b: list[u8]) -> UUID:
    if len(b) != 16: raise ValueError("bytes is not a 16-char string")
    r = NAMESPACE_DNS
    r.hi, r.lo = _be64(b, 0), _be64(b, 8)
    return r
def _be64(b: list[u8], at: int) -> u64:
    r: u64 = 0
    for i in range(at, at + 8): r = r << 8 | u64(b[i])
    return r

# Random; the usual choice.
def uuid4() -> UUID: return _make(_random(), _random(), 4)
# From the current time.
def uuid1() -> UUID:
    t = u64(int(cys_time_now() * 1e6) * 10 + _GREGORIAN) + (_random() & 7)
    return _make(t << 32 | (t >> 32 & 0xFFFF) << 16 | t >> 48, _random() | u64(1) << 40, 1)
# Starts with the time in milliseconds, so that new values sort after old ones: good for database keys.
def uuid7() -> UUID: return _make(u64(int(cys_time_now() * 1000)) << 16 | (_random() & 0xFFFF), _random(), 7)
# From a namespace and a name, with md5 (3) or sha1 (5).
def uuid3(namespace: UUID, name: str) -> UUID: return _named(hashlib.md5(namespace.bytes + name.encode()), 3)
def uuid5(namespace: UUID, name: str) -> UUID: return _named(hashlib.sha1(namespace.bytes + name.encode()), 5)
def _named(h: hashlib.Hash, version: int) -> UUID:
    d = h.digest()
    return _make(_be64(d, 0), _be64(d, 8), version)
