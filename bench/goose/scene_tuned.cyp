# parallel lists, 3 x 4 matrices, u32 child links
#
# The scene as an arena: the parts of node i lie at position i of several lists, so that each pass reads only what it needs. A place is a
# matrix of three rows of four numbers. C compilers do the arithmetic of such a row with one instruction.
from rng import xs_next, xs_mod

DEPTH = 13                               # BENCH_N
FRAMES = 16
MAX_KIDS = 4
ROOM = 1 << 21                           # nodes to reserve room for; it costs address space, not memory, and there may be more

struct Row:
    x: f32
    y: f32
    z: f32
    w: f32
    def __add__(self, o: Row) -> Row: return Row(self.x + o.x, self.y + o.y, self.z + o.z, self.w + o.w)
    def __mul__(self, k: f32) -> Row: return Row(self.x * k, self.y * k, self.z * k, self.w * k)

# A rotation, and in w the shift. The fourth row of such a matrix is always LAST.
struct Matrix:
    a: Row
    b: Row
    c: Row

LAST = Row(0, 0, 0, 1)
IDENTITY = Matrix(Row(1, 0, 0, 0), Row(0, 1, 0, 0), Row(0, 0, 1, 0))

@inline
def combine(p: Row, m: Matrix) -> Row: return m.a * p.x + m.b * p.y + m.c * p.z + LAST * p.w
@inline
def compose(p: Matrix, m: Matrix) -> Matrix: return Matrix(combine(p.a, m), combine(p.b, m), combine(p.c, m))

# One of twelve rotations around an axis, and a shift
def random_matrix(r: u64) -> Matrix:
    axis, quarter = xs_mod(r, 3), xs_mod(r >> 8, 4)
    c: f32 = 1 if quarter == 0 else -1 if quarter == 2 else 0
    s: f32 = 1 if quarter == 1 else -1 if quarter == 3 else 0
    x, y, z = f32(xs_mod(r >> 16, 9)), f32(xs_mod(r >> 24, 9)), f32(xs_mod(r >> 32, 9))
    if axis == 0: return Matrix(Row(1, 0, 0, x), Row(0, c, -s, y), Row(0, s, c, z))
    if axis == 1: return Matrix(Row(c, 0, s, x), Row(0, 1, 0, y), Row(-s, 0, c, z))
    return Matrix(Row(c, -s, 0, x), Row(s, c, 0, y), Row(0, 0, 1, z))

class Scene:
    ids: list[i32] = []
    local: list[Matrix] = []
    world: list[Matrix] = []
    kids: list[u32] = []                 # those of node i are kids[first[i]:first[i + 1]]
    first: list[u32] = [0]

    def __init__(self):
        self.ids.reserve(ROOM)
        self.local.reserve(ROOM)
        self.world.reserve(ROOM)
        self.kids.reserve(ROOM)
        self.first.reserve(ROOM + 1)

    # A node gets its number, and the places for its links, before its children are built.
    def build(self, depth: int, seed: u64) -> u32:
        r = xs_next(seed)
        me, place = len(self.ids), len(self.kids)
        count = 1 + xs_mod(r >> 40, MAX_KIDS) if depth > 0 else 0
        self.ids.append(i32(me))
        self.local.append(random_matrix(r))
        self.world.append(IDENTITY)
        for _ in range(count): self.kids.append(0)
        self.first.append(u32(place + count))
        for i in range(count): self.kids[place + i] = self.build(depth - 1, xs_next(r +% u64(i)))
        return u32(me)

    def animate(self, phase: i32, step: f32):
        for i in range(len(self.ids)):
            if self.ids[i] % 7 == phase:
                self.local[i].a.w = step
                self.local[i].c.w = 8 - step

    # Moves the children of a node whose own place is known, and all that is below them.
    def update(self, i: u32):
        for j in range(self.first[i], self.first[i + 1]):
            k = self.kids[j]
            self.world[k] = compose(self.world[i], self.local[k])
            if self.first[k] != self.first[k + 1]: self.update(k)

    # Where everything ended up, as an int
    def total(self) -> int: return sum(int(m.a.w + m.b.w + m.c.w) for m in self.world)

def main():
    scene = Scene()
    root = scene.build(DEPTH, 12345)
    total = 0
    for frame in range(FRAMES):
        scene.animate(i32(frame % 7), f32(frame % 5))
        scene.world[root] = compose(IDENTITY, scene.local[root])
        scene.update(root)
        total += scene.total()
    print(len(scene.ids), total, sep="\n")
