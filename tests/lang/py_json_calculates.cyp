# Calculations, comparisons and copies with values of json, and lists that are put behind themselves
import json

v = json.loads('{"zero": 0.0, "z": 0, "big": 9007199254740993, "near": 9007199254740992.0, "t": true, "x": 2.5, "n": 7, "s": "ab", "l": [1, 2], "o": {"k": 1}, "none": null}')
print(-v["zero"], -v["z"], -v["x"], -v["n"], -v["t"], abs(v["x"]), abs(-v["n"]), 0.0 - v["zero"])
print(v["big"] == v["near"], v["big"] == 9007199254740992.0, v["near"] == 9007199254740993, v["big"] > v["near"], v["near"] < v["big"], v["n"] == 7.0, v["t"] == 1)
print(v["n"] / 2, v["n"] // 2, v["n"] % 4, v["n"] ** 2, v["n"] ** -1, 7 // v["x"], -7 % v["x"], v["x"] * v["t"], v["t"] + v["t"], v["s"] * 2, 2 * v["l"], v["l"] + [3])
for name in ["z", "x", "n", "t", "s", "l", "o", "none"]:
    row: list[str] = []
    for other in ["z", "x", "n", "t", "s", "l", "o", "none"]:
        try: row.append("T" if v[name] < v[other] else "F")
        except TypeError: row.append("-")
        row.append("=" if v[name] == v[other] else "!")
        try: row.append(str(v[name] + v[other]))
        except TypeError: row.append("?")
    print(name, " ".join(row))
print(sorted([v["x"], v["n"], v["z"], v["t"]]), max(v["x"], v["n"]), bool(v["zero"]), bool(v["none"]), bool(v["o"]), not v["s"])
print(str(v["x"]), repr(v["s"]), int(v["x"]), float(v["n"]), f"{v['n']:04d} {v['x']:.3f} {v['s']:>4}|", len(v), len(v["s"]))
print(2 in v["l"], 2.0 in v["l"], "a" in v["s"], "k" in v["o"], v["l"].index(2), v["l"].count(1), v["l"][-1], v["l"][::-1], v["s"][1])
w = v["l"]
w.append(3)
w += [4]
w.insert(0, 0)
w.remove(2)
w.reverse()
print(v["l"], w is not None, json.dumps(v["l"][1:3]), v["l"] == [4, 3, 1, 0], v["l"] < [4, 4], v["o"] == {"k": 1})
print(v["o"].setdefault("k", 5), v["o"].setdefault("m", [1]), v["o"], v["o"].pop("k"), v["o"].pop("k", None), v["o"].get("k"), v["o"].get("m"))
