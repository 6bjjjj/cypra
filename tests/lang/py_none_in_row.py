# None in a row of values of several types
for r in [("a", 1), ("b", None)]: print(r, None in r, 1 in r, None not in r)
d = {"a": 1, "b": None, "c": "x"}
print(None in d.values(), "x" in d.values(), None in d, 5 in d.values())
xs = [1, None, "y"]
print(None in xs, "y" in xs, 1 in xs)
ys = [3, None]
print(None in ys, 3 in ys, None in [1, 2], None in {"k": 2}, None in (1, 2), None in ())
t = (1, "a", None)
print(None in t, "a" in t)
def has(v): return None in v
print(has((1, None)), has([None]), has([2.5]), has({None}), has({"a"}))
