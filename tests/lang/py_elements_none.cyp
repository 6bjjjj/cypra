# None among the elements or the keys is a value like others for next(), min(), max() and sorted(); only an order between it and a number is an error.
from typing import Optional
class Node:
    def __init__(self, name: str, up: "Optional[Node]" = None):
        self.name = name
        self.up = up
a = Node("a"); b = Node("b", a)
ns = [a, b]
x = next((n.up for n in ns), b); print(x is None)
x = next((n.up for n in ns if n.name == "b"), None); print(x.name if x else x)
x = next((n.up for n in ns if n.name == "zz"), b); print(x.name if x else x)
v: list[Optional[int]] = [None, 2, None]
print(next((i for i in v), 0), next((i for i in v if i), 0), next((i for i in v if i == 9), None))
print(next(i for i in v), next(iter(v)), next(iter(v), 5))
print(max(v, key=lambda i: i or 0), min(v, key=lambda i: i or 0), max((i for i in v), key=lambda i: 0))
def best(p: str) -> Optional[int]:
    return None if p == "x" else len(p)
print(max(["x"], key=best), min(["abc", "ab"], key=best))
def tried(k: int) -> str:
    try:
        if k == 0: return max(["x", "ab"], key=best)
        if k == 1: return "TypeError"
        if k == 2: return str(min(v))
        if k == 3: return str(sorted(["a", "z"], key=rank.get))
        if k == 4: return max(["a", "z"], key=rank.get)
        if k == 5: return min(["z", "a"], key=rank.get)
        return str(max((i for i in v), default=3))
    except TypeError: return "TypeError"
rank = {"a": 3, "b": 1}
print(sorted(["a", "b"], key=rank.get), max(rank, key=rank.get), min(rank, key=rank.get), max(["b", "a"], key=rank.get), sorted(rank, key=rank.get, reverse=True), sorted([], key=rank.get), min(["z"], key=rank.get))
words = ["z"]; words.sort(key=rank.get); print(words)
print([tried(k) for k in range(7)])
print(max(rank.items(), key=lambda kv: kv[1]), max(rank.values()), max(len(k) for k in rank), min((k for k in rank), key=rank.get), max([k for k in rank], key=rank.get, default="q"))
