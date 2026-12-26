d = {"a": 5, "b": 2.5, "c": "xy", "d": None, "e": True, "f": [1, "z"], "g": b"\x00a"}
print(f"{d['a']:5d}|{d['b']:.3f}|{d['c']:>5}|{d['a']:x}|{d['e']:d}|{d['d']}|{d['f']}|{d['g']}|{d['a']:,}|{d['b']!r:>8}")
for k, s in [("d", ">5"), ("f", "5"), ("c", "d")]:
    try: print(format(d[k], s))
    except (TypeError, ValueError) as e: print(type(e).__name__, e)
print("%s %d %5.2f %r %c%c" % (d["c"], d["a"], d["b"], d["c"], d["a"] + 60, "z"))
try: print("%d" % d["c"])
except TypeError as e: print(e)
print(isinstance(d["g"], bytes), isinstance(d["c"], bytes), d["g"].decode(), d["g"][1], d["c"][0], d["c"][::-1], d["f"][:1], d["f"][-1], d["g"] + b"b", b"a" in d["g"], 0 in d["g"])
d["f"].append(3)
d["f"].insert(0, "first")
d["f"].extend([None, 2.5])
d["f"] += ["last"]
print(d["f"], d["f"].index("z"), d["f"].count(3), len(d["f"]))
d["f"].remove("z")
d["f"].reverse()
print(d["f"], d["c"] or 1, d["d"] or 1, d["a"] if d["e"] else "x")
xs = list(d["f"])
xs.append(5)
xs.append("t")
xs[0] = 1.5
print(xs, " ".join(["a", d["c"]]), " ".join({"w": ["p", "q"], "n": 1}["w"]))
for k in ["d", "a", "f"]:
    try: d[k].upper()
    except AttributeError as e: print(e)
def of_type(v): return "number" if isinstance(v, (int, float)) else "text" if isinstance(v, str) else "bytes" if isinstance(v, bytes) else "other"
print([of_type(v) for v in d.values()])
import json
try: json.dumps({"a": 1, "b": b"x"})
except TypeError as e: print(e)
try: json.dumps([b"x"])
except TypeError as e: print(e)
