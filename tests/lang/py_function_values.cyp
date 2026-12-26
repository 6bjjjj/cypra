# Functions as values that have parameters which are given by name only: these keep their default values, since such a value is called by position
from hashlib import md5, sha256, sha1

HASHES = (sha256, md5)
def heads(value: str):
    for h in HASHES: print(h(value.encode()).hexdigest()[:8])
heads("abc")
print([h(b"x").digest_size for h in [md5, sha1, sha256]])

def one(a: int, *, b: int = 5) -> int: return a + b
def two(a: int, *, b: int = 7, c: str = "") -> int: return a * b + len(c)
for f in (one, two): print(f(3))
table = {"one": one, "two": two}
for name in ["one", "two"]: print(name, table[name](10))
print(two(2, c="ab"), one(1, b=1))
pick = one
for k in range(2):
    print(pick(k))
    pick = two
class Shop:
    def low(self, n: int, *, tax: int = 1) -> int: return n + tax
    def high(self, n: int, *, tax: int = 100) -> int: return n + tax
s = Shop()
for m in [s.low, s.high]: print(m(5))
