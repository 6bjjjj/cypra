# Several objects at once: each has a variable of its own, for the race check too; properties as targets
class P:
    _x: int = 0
    @property
    def x(self) -> int: return self._x
    @x.setter
    def x(self, v: int): self._x = v * 10
p, q = P(), P()
p.x, q.x = 1, 2
print(p.x, q.x)
p, q = q, p
print(p.x, q.x)
xs = [[1], [2], [3]]
xs[0], xs[2] = xs[2], xs[0]
print(xs)
def order(s: str) -> list[str]:
    print(s, end=" ")
    return [s]
(a, b), c, xs[len(order("index"))] = (order("1"), 2), order("3"), [9]
print(a, b, c, xs)

TABLE: list[u16] = [u16(1), u16(2)]
class World:
    cells: list[u16] = []
class Shared:
    n: int = 0
_known: dict[int, Shared] = {}
def shared() -> Shared:
    _known[0] = Shared()
    return _known[0]
class Drawer:
    s: Shared
    names: list[int] = []
    def draw(self, w: World):
        a, b = w, self.names
        b.append(len(a.cells))
def work() -> int: return int(TABLE[1])
def main():
    d = Drawer(shared())
    w = World()
    d.draw(w)
    w.cells.append(u16(3))
    t = spawn work()
    print(t.join(), d.names)
main()
