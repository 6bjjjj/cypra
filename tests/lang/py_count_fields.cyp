# d[k] = d.get(k, x) + y with keys and dictionaries that are fields: one lookup, the same result
from dataclasses import dataclass
@dataclass
class Token:
    kind: str
    text: str
    size: int
class Counter2:
    def __init__(self) -> None:
        self.seen: dict[str, int] = {}
        self.sizes: dict[int, float] = {}
    def add(self, t: Token) -> None:
        self.seen[t.text] = self.seen.get(t.text, 0) + 1
        self.seen[t.kind] = self.seen.get(t.kind, 100) - t.size
        self.sizes[t.size] = self.sizes.get(t.size, 0.5) * 2.0
c = Counter2()
for t in [Token("op", "+", 1), Token("op", "-", 1), Token("id", "+", 2), Token("id", "a long name of a variable", 24), Token("op", "+", 1)]: c.add(t)
print(c.seen, c.sizes)
pairs = [("a", 1), ("b", 2), ("a", 5)]
total: dict[str, int] = {}
for p in pairs: total[p[0]] = total.get(p[0], 0) + p[1]
print(total)
t = Token("x", "y", 0)
d = {"y": 1}
for i in range(3):
    d[t.text] = d.get(t.text, 7) + 1
    t.text += "y"
print(d)
