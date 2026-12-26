# Methods of bytes on a value that may be None, and bytes inside of bytes
d = {"a": b" x,y ", "n": b""}
print(d.get("a").decode(), d.get("a").strip(), d.get("a").split(b","), d.get("a").replace(b"x", b"z"), d.get("a").hex())
try: print(d.get("b").decode())
except AttributeError as e: print(e)
best = None
for v in d.values():
    if best is None or len(v) > len(best): best = v
print(best.decode().strip(), best.find(b"y"), best.startswith(b" "))
sep = b"," + b"y"
print(b"x" in best, sep in best, b"xy" in best, b"" in best, b"" in b"", b"a" in b"", 120 in best, b"x" not in best)
def has(part, data): return part in data
print(has(b"y ", best), has(b"q", best))
def count(parts, data): return sum(1 for p in parts if p in data)
print(count([b"x", b"y", b"z"], best))
