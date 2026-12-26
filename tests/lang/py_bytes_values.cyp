# The elements of bytes are ints where Python programs expect them to be (compared with Python).
import math
from collections import Counter
data = "héllo wörld".encode("utf-8")
print(sum(data), max(data), min(data), math.prod(data[:4]), sum(data) / len(data))
print(data[0] < 300, data[1] > -1, data[0] == 104, data[0] * 256 + data[1], data[0] << 8)
c = Counter(data)
print(c.most_common(3), c[ord("l")], c[108])
pairs = {}
for a, b in zip(data, data[1:]):
    pairs[(a, b)] = pairs.get((a, b), 0) + 1
print(len(pairs), pairs[(104, 195)])
ids = list(data)
ids.append(300)
ids.extend(b"AB")
print(ids[-4:], ids[0] + ids[1], ids[1] * ids[2], ids[0] - ids[1])
print(sorted(data)[:5], sorted(data, reverse=True)[:3], sorted(set(data))[:5])
counts = {}
for pair in zip(ids, ids[1:]):
    counts[pair] = counts.get(pair, 0) + 1
best = max(counts, key=counts.get)
print(best, counts[best])

# bytes print as in Python
raw = b"ab\x00\xff'"
print(raw, len(raw), raw[0], raw[1:3], [raw], (raw, 1), {1: raw})
print(str(raw), repr(raw), f"{raw}", f"{raw!r}")
print(raw == b"ab", raw + b"x", raw * 2, b'say "hi"', b"it's", b'both \' and "', b"\t\n\r\\")
print(bytes([1, 2, 65]), bytes(3), "héllo".encode())
print(b"".join([b"a", b"bc"]), b", ".join([b"x", b"y", b"z"]), b"-".join([]), b"+".join(x for x in [b"p", b"q"]))
print(b"\xff\xfeab".decode("utf-8", errors="replace"), b"ok".decode("utf-8"), b"ok".decode())
