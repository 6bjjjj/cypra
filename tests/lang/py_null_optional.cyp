# null of a document where a number, a text or nothing may stand
import json
doc = json.loads('{"port": null, "a": 1, "b": null, "s": "x", "f": 2.5, "t": true}')
port: int | None = doc["port"]
other: int | None = doc["a"]
name: str | None = doc["b"]
ratio: float | None = doc["f"]
flag: bool | None = doc["t"]
print(port, other, name, ratio, flag)
def show(x: int | None = 7, s: str | None = "none") -> str: return f"{x} {s}"
print(show(doc["port"], doc["b"]), show(doc["a"], doc["s"]), show())
def maybe(n: int) -> int | None: return n if n else None
def text(n: int) -> str | None: return "x" if n else None
print(maybe(0) == doc["b"], doc["b"] == maybe(0), maybe(1) == doc["a"], maybe(0) == doc["a"], maybe(1) == doc["b"], maybe(2) != doc["a"])
print(text(1) == doc["s"], doc["s"] == text(0), text(0) == doc["b"], text(1) == doc["a"], maybe(1) == doc.get("zzz"), maybe(0) == doc.get("zzz"))
print(maybe(1) in (doc["b"], doc["a"]), maybe(0) in (doc["b"], doc["a"]), maybe(0) in (doc["a"], 3), text(1) in (doc["a"], doc["s"]))
t = (doc["b"], doc["a"])
print(maybe(1) in t, maybe(0) in t, maybe(5) in t, text(1) in t)
rows = json.loads('[1, null, "x"]')
print(maybe(0) in rows, maybe(1) in rows, maybe(3) in rows, text(1) in rows)
nothing = None
print(doc["b"] is nothing, nothing is doc["b"], doc["a"] is nothing, doc["a"] is not nothing, doc.get("zzz") is nothing, doc["b"] is None)
def nobody(): pass
print(doc["b"] is nobody(), doc["a"] is nobody(), nobody() is not doc["a"])
# and one that gets a value of a document later: the same object again
def runs(rows) -> int:
    seen = None
    n = 0
    for r in rows:
        if seen is r: n += 1
        if r is seen: n += 10
        seen = r
    return n
pair = json.loads('[{"id": 1}, {"id": 1}]')
print(runs([pair[0], pair[0], pair[1], pair[1], pair[0]]))
items = [{"id": 1, "p": None}, {"id": 2, "p": 1}]
back = json.loads(json.dumps(items))
print([r["p"] for r in items] == [r["p"] for r in back])
only = None
print(doc["b"] == only, only == doc["b"], doc["a"] == only, doc["a"] != only)
lists = json.loads('{"l": [1, 2], "d": {"k": 1}, "a": 1}')
w = (lists["l"], lists["a"], [1, 2], {"k": 1})
print([1, 2] in w, w.count([1, 2]), w.count(lists["l"]), w.count({"k": 1}), w.count(lists["d"]), w.index({"k": 1}), w.count([1, 2, 3]))
print([1, 2] in (lists["l"], lists["d"]), [1, 3] in (lists["l"], lists["a"]), maybe(1) == 1.0, maybe(0) == 1.0, maybe(1) in (1.0, 2.5))
