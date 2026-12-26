# A default of a wider number type than the values: the result has the common type, so float() shows the same text as in Python.
d = {(1, 2): 7}
print(float(d.get((1, 2), float("inf"))), d.get((3, 4), float("inf")))
print(min([(3, 4), (1, 2)], key=lambda p: d.get(p, float("inf"))))
counts = {"a": len("a"), "b": len("ab")}
counts["c"] = len("abc")
print(float(counts.get("a", 0.5) + 1), counts.get("z", 0.5), float(counts.pop("b", 2.5)), counts.pop("q", 2.5), counts)
it = iter([1, 2])
print(float(next(it, 0.5)), float(next(it, 0.5)), next(it, 0.5))
print(float(max([1, 2, 3], default=0.5)), max([], default=0.5), float(min([4, 5], default=9.5)))
class P:
    def __init__(self): self.n = 3
p = P()
print(float(getattr(p, "n", 1.5)), getattr(p, "m", 1.5))
