# json with random keys of numbers, sorted; whole numbers against floats, exactly; lists put behind themselves
import json, random
def key(r):
    return r.randrange(-50, 200)
def main():
    r = random.Random(77)
    for round in range(60):
        d = {}
        for _ in range(r.randrange(0, 12)): d[key(r)] = r.randrange(1000)
        f = {}
        for _ in range(r.randrange(0, 8)): f[r.randrange(-40, 40) / 4] = [r.randrange(9)]
        s = {}
        for _ in range(r.randrange(0, 8)): s["k" + str(r.randrange(120))] = {r.randrange(20): 1, r.randrange(20): 2}
        print(json.dumps(d, sort_keys=True), json.dumps(f, sort_keys=True), json.dumps(s, sort_keys=True))
        print(json.dumps({"x": d, "y": d}, sort_keys=True, indent=2), json.dumps({"x": d}), json.dumps({"q": f}, sort_keys=True, separators=(",", ":")))
    big = [0, 1, 2 ** 53, 2 ** 53 + 1, 2 ** 53 - 1, -(2 ** 53) - 1, 2 ** 62, 2 ** 62 + 1, 9223372036854775807, -9223372036854775807]
    fl = [0.0, -0.0, 1.0, 2.0 ** 53, 2.0 ** 53 + 2, -(2.0 ** 53), 2.0 ** 62, 2.0 ** 63, -(2.0 ** 63), 0.5, 1e300]
    v = json.loads(json.dumps({"i": big, "f": fl}))
    for a in v["i"]:
        row = ""
        for b in v["f"]: row += "".join(["T" if t else "F" for t in [a == b, a < b, a <= b, a > b, a >= b, b == a, b < a, b <= a, b > a, b >= a, a != b]]) + " "
        print(a, row)
    print([-x for x in v["f"]], [-x for x in v["i"]])
    w = json.loads('{"l": [1, [2], "x"]}')
    w["l"].extend(w["l"])
    w["l"] += w["l"]
    w["l"].extend([5, 6])
    w["l"] += [7]
    print(w, len(w["l"]))
main()
