# mixed *args, fields made by other methods, binary files, frozenset
def row(*cells): return [str(c) for c in cells]
print(row("a", 1, 2.5), row(1, 2))
def show(*xs):
    out = ""
    for x in xs:
        if isinstance(x, str): out += x.upper()
        else: out += f"<{x}>"
    return out + "|" + ",".join(str(x) for x in xs) + f"|{len(xs)}"
print(show("a", 1, 2.5, None is None), show(1, 2))
class Game:
    def __init__(self, size: int):
        self.size = size
        self.reset()
    def reset(self):
        self.score = 0
        self.names = ["a"]
        self.pos = (self.size, 1.5)
g = Game(3)
g.score += 5
print(g.score, g.names, g.pos)
g.reset()
print(g.score)
with open("py_natural3.bin", "wb") as f: f.write(b"\x00\x01ab\ncd")
with open("py_natural3.bin", "rb") as f: data = f.read()
print(len(data), data[1], data[2:4].decode())
with open("py_natural3.bin", "rb") as f:
    for line in f: print(len(line))
a = frozenset([1, 2, 3])
d = {a: "x", frozenset({4}): "y"}
print(d[frozenset({3, 2, 1})], 2 in a, len(a | frozenset([9])), a == frozenset((3, 1, 2)), a & frozenset([1]), frozenset([1]) <= a)
seen = set()
seen.add(frozenset("ab"))
print(frozenset("ba") in seen, len({frozenset([1, 2]), frozenset([2, 1])}))
import json
with open("py_natural3.json", "w") as f: json.dump({"k": [1, 2]}, f)
with open("py_natural3.json", "rb") as f: print(json.load(f)["k"][1])
import os
os.remove("py_natural3.bin")
os.remove("py_natural3.json")
