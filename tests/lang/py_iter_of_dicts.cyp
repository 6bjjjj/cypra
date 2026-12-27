# iter() of a dict or a set notices that elements came or went; and `xs[i] += (i := 2)` stores where i pointed before
def follow(d: dict[str, int]) -> list[str]:
    seen: list[str] = []
    it = iter(d)
    seen.append(next(it))
    d["z"] = 26
    try:
        seen.append(next(it))
    except RuntimeError as e:
        seen.append("error: " + str(e))
    return seen

def fill(s: set[int]) -> str:
    it = iter(s)
    first = next(it)
    s.add(first + 1)
    try:
        return f"{first} then {next(it, -1)}"
    except RuntimeError as e:
        return f"{first} error: {e}"

def late(d: dict[int, int]) -> str:
    it = iter(d)
    d.clear()
    try:
        return str(next(it, -1))
    except RuntimeError as e:
        return f"error: {e}"

print(follow({"a": 1, "b": 2, "c": 3}), fill({5}), late({1: 1, 2: 2}))
it = iter({"x": 1, "y": 2})
print(next(it), list(it), next(it, "end"))
print(sorted(iter({3, 1, 2})), [k for k in iter({"p": 0})])

class Box:
    def __init__(self, v: int) -> None:
        self.v = v

def item(xs: list[int], i: int) -> int:
    xs[i] += (i := 2)
    return i

def entry(d: dict[int, int], k: int) -> int:
    d[k] += (k := 7)
    return k

def field(a: Box, b: Box) -> int:
    a.v += (a := b).v
    return a.v

xs = [10, 20, 30]
print(item(xs, 0), xs)
d = {1: 100, 7: 700}
print(entry(d, 1), d)
a, b = Box(1), Box(50)
print(field(a, b), a.v, b.v)
