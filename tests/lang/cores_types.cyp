# Loops on all cores with structs, enums, optional values, tuples, sized ints and f32: the same bits as in the ordinary loop.
struct Vec:
    x: f32
    y: f32
    def __add__(self, o: Vec) -> Vec: return Vec(self.x + o.x, self.y + o.y)
    def move(self, k: int):
        self.x += f32(k) * 0.1
        self.y -= 0.3
struct Cell:
    pos: Vec
    tags: list[str]
    count: u8
enum Shape:
    Circle(r: float)
    Box(w: float, h: float)
    Nothing
class Item:
    at: Vec
    next: Item?
    kind: Shape
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def shape(n: int) -> Shape: return Shape.Circle(work(n) / 7) if n % 3 == 0 else (Shape.Box(n / 3, float(work(n))) if n % 3 == 1 else Shape.Nothing)
def area(s: Shape) -> float:
    match s:
        case Circle(r): return r * r * 3.0
        case Box(w, h): return w * h
        case Nothing: return -1.0
def find(n: int) -> int?: return None if work(n) % 3 == 0 else work(n)
def item(n: int) -> Item?: return None if n % 4 == 0 else Item(Vec(f32(n), 0.5), Item(Vec(1.0, f32(n)), None, Shape.Nothing) if n % 2 else None, shape(n))
def main():
    n = 100
    vs = [Vec(f32(i), 0.25) for i in range(n)]
    for i in range(n): vs[i].move(work(i))
    for i in range(n): vs[i] = vs[i] + Vec(f32(work(i)), 1.5)
    print(vs[7], vs[99], str(vs)[:200])
    cells = [Cell(Vec(0.0, 0.0), [str(i)], 0) for i in range(n)]
    for i in range(n):
        cells[i].pos.x = f32(work(i)) / 3.0
        cells[i].count += u8(work(i) % 100)
    for i in range(n): cells[i].tags = [f"{work(i)}", "b"]
    for c in cells[:5]: print(c)
    shapes = [shape(i) for i in range(n)]
    print(shapes[:7], [area(s) for s in shapes][:7])
    got: list[int?] = []
    for i in range(n): got.append(find(i))
    print(got[:20], len([g for g in got if g is None]))
    items = [item(i) for i in range(n)]
    print([(it.at.x, area(it.kind), it.next is None) if it is not None else (f32(0), 0.0, True) for it in items][:8])
    pairs = [(i, find(i), Vec(f32(i), 1.0), f"{work(i)}") for i in range(n)]
    print(pairs[3], pairs[98])
    d: dict[str, (int, Vec)] = {}
    for i in range(n):
        v = Vec(f32(work(i)), f32(i))
        d[f"k{i % 11}"] = (work(i), v)
    print(d["k3"], len(d))
    picture: list[u8] = [0] * (64 * 48)
    for y in range(48):
        for x in range(64): picture[y * 64 + x] = u8((x * y + work(x + y)) % 256)
    blurred = picture[:]
    for y in range(1, 47):
        for x in range(1, 63):
            p = y * 64 + x
            blurred[p] = u8((int(picture[p - 1]) + int(picture[p]) * 2 + int(picture[p + 1]) + int(picture[p - 64]) + int(picture[p + 64])) // 6)
    h: u32 = 0
    for b in blurred: h = h *% 31 +% u32(b)
    print(h, sum([int(b) for b in blurred]))
    low: i32 = 2147483647
    high: i8 = -128
    for i in range(n):
        low = min(low, i32(work(i) - 3 * i))
        high = max(high, i8(work(i) % 120))
    print(low, high)
    first: Vec? = None
    for i in range(n):
        if work(i) % 13 == 5 and first is None: first = Vec(f32(i), 2.0)
    print(first)
    s: f32 = 0.0
    for v in vs: s += v.x * v.y
    print(s)
    mean = Vec(0.0, 0.0)
    for i in range(n): mean = mean + Vec(f32(work(i)), vs[i].y)
    print(mean)
main()
