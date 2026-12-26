# Methods that use a field whose type only a later method makes known; the ones that nobody calls are checked without that knowledge
class Graph:
    def __init__(self) -> None: self.near = {}
    def show(self) -> None:
        for v in self.near: print(v, "->", " ".join([str(w) for w in self.near[v]]))
    def text(self, v: int) -> str: return "+".join(f"{w}!" for w in self.near[v])
    def back(self, v: int) -> list[int]: return list(reversed(self.near[v]))
    def fixed(self, v: int): return tuple(self.near[v])
    def order(self, v: int): return sorted(self.near[v], key=lambda w: -w)
    def add(self, a: int, b: int) -> None:
        if a in self.near: self.near[a].append(b)
        else: self.near[a] = [b]

g = Graph()
g.add(1, 2)
g.add(1, 7)
g.add(2, 1)
g.show()
print(g.text(1), g.back(1), g.fixed(1), g.order(1))
