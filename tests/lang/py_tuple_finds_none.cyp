# count() and index() of a tuple find None, null and values that may be None
import json
doc = json.loads('{"a": 1, "b": null, "s": "x"}')
t = (doc["a"], doc["b"], "x", 2.0)
print(None in t, t.count(None), t.count(doc["b"]), t.count(1), t.count("x"), t.count(2), t.count(doc["s"]), t.index(None), t.index("x"), t.index(2))
def maybe(n: int) -> int | None: return n if n else None
u = (maybe(1), maybe(0), 3, "x")
print(None in u, u.count(None), u.count(1), u.count(3), u.count(maybe(0)), u.count(maybe(3)), u.index(None), u.index(3), u.index(maybe(3)), u.index("x"))
for what in (None, 1):
    try: print((1, 2, 1).count(what), (4, 1).index(what))
    except ValueError as e: print(e)
v = (1, None, "a", None)
print(v.count(None), v.index(None), v.count("a"), v.count(1.0), v.count(True))
