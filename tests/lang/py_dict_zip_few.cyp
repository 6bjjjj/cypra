# dict(zip(names, values)) and the loop that says the same: a few short texts are put into a new dict in one go (fill of textkey.h)
def made(names: list[str], values: list[int], a: int, n: int) -> dict[str, int]:
    return dict(zip(names[a:a + n], values[a:]))

def turned(values: list[int], names: list[str]) -> dict[str, int]:
    return {k: v for v, k in zip(values, names)}

def written(names: list[str], values: list[int], old: dict[str, int]) -> str:
    d: dict[str, int] = {}
    k, v = "none", -1
    for k, v in zip(names, values): d[k] = v
    for k, v in zip(names, values): old[k] = v
    return f"{k} {v} {d} {len(d)} {old}"

def pairs(names: list[str]) -> dict[str, str]: return dict(zip(names, names[1:]))
def none(names: list[str], values: list[float]) -> dict[str, float]: return dict(zip(names, values))

names = ["a", "b", "a", "", "\u00e9", "b", "fifteen letters", "a", "c", "d", "e", "f"]
long = ["a", "a text of more than sixteen letters", "b", "a text of more than sixteen letters", "a"]
values = [k * 7 - 3 for k in range(12)]
for n in range(12):
    d = made(names, values, 0, n)
    e = made(names, values, n, 9)
    print(n, d, e, len(d), d.get("a"), d.get(""), "b" in d, "x" in d, turned(values[:n], names))
    # it grows, shrinks and is walked over like every other dict
    for k in range(10): d[f"new {k}"] = k
    if "a" in d: del d["a"]
    d["a"] = 100
    print(list(d.items()), d == made(names, values, 0, n), e == made(names, values, n, 9))
    print(written(names[:n], values, {}), written(names[:n], values, {"b": 1, "z": 2}), written(long[:n], values, {}))
    print(pairs(names[:n]), pairs(long[:n]))
print(none(["x", "y", "x"], [0.5, -0.0, 1e300]), made([], [], 0, 5))
d = made(names, values, 0, 5)
d.clear()
d["b"] = 1
print(d, d.popitem(), d)
c = made(names, values, 3, 4).copy()
c["b"] += 5
c |= made(names, values, 0, 8)
print(c)
total = 0
for r in range(20000):
    x = made(names, values, r % 9, r % 10)
    total += len(x) + sum(x.values())
print(total)
try:
    for k, v in zip(names, values):
        d[k] = v
        if len(d) > 3: raise ValueError(k)
except ValueError as e: print(e, d)

# a piece of a longer text of 16 letters or more as a key of a small dict: it is found again
s = "abcdefghijklmnopqrstuvwxyz0123456789" * 3
for size in (14, 15, 16, 20, 32, 33, 50):
    many: dict[str, int] = {}
    for i in range(7):
        for _ in range(3): many[s[i:i + size]] = many.get(s[i:i + size], 0) + 1
    print(size, len(many), sorted(many.values()), s[2:2 + size] in many, s[9:9 + size] in many)
