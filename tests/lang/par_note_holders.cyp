# the list may be part of an object, a dictionary, a tuple, a struct or a variable of the function around
class World:
    def __init__(self):
        self.cells = [1, 2, 3, 4]
        self.scale = 2
struct Pair:
    left: list[int]
    k: int
def in_object(w: World, out: list[int]):
    parallel for i in range(4): out[i] = w.cells[3 - i] * w.scale
def in_dict(d: dict[str, list[int]], out: list[int]):
    parallel for i in range(4): out[i] = d["a"][0] + i
def in_tuple(t: tuple[int, list[int]], out: list[int]):
    parallel for i in range(4): out[i] = t[1][0] + i
def in_struct(p: Pair, out: list[int]):
    parallel for i in range(4): out[i] = p.left[0] + p.k
def in_closure(rows: list[list[int]]) -> list[int]:
    def run(out: list[int]):
        parallel for i in range(4): out[i] = len(rows) + rows[0][0]
    run(rows[0])
    return rows[0]
w = World()
in_object(w, w.cells)
print(w.cells)
d = {"a": [1, 2, 3, 4]}
in_dict(d, d["a"])
print(d)
t = (1, [1, 2, 3, 4])
in_tuple(t, t[1])
print(t)
p = Pair([1, 2, 3, 4], 5)
in_struct(p, p.left)
print(p.left)
print(in_closure([[1, 2, 3, 4], [5]]))
other = [0] * 4
in_object(w, other)
in_dict(d, other)
in_tuple(t, other)
in_struct(p, other)
print(other)
