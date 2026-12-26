# class nodes, each with a list of its children
#
# A tree of nodes that have a place relative to their parent. In every frame a seventh of them moves, then the place of each in the world is
# computed from the top down, and all are added up. Rotations are quarter turns and distances whole numbers, so that f32 is exact.
from rng import xs_next, xs_mod

DEPTH = 13                               # BENCH_N
FRAMES = 16
MAX_KIDS = 4

struct Vec3:
    x: f32
    y: f32
    z: f32
    def __add__(self, o: Vec3) -> Vec3: return Vec3(self.x + o.x, self.y + o.y, self.z + o.z)
    def __mul__(self, k: f32) -> Vec3: return Vec3(self.x * k, self.y * k, self.z * k)
    def dot(self, o: Vec3) -> f32: return self.x * o.x + self.y * o.y + self.z * o.z

# A rotation, given by its rows, and then a shift
struct Transform:
    a: Vec3
    b: Vec3
    c: Vec3
    shift: Vec3
    # (p @ q) does what q does and then what p does.
    def __matmul__(self, o: Transform) -> Transform:
        return Transform(o.a * self.a.x + o.b * self.a.y + o.c * self.a.z,
                         o.a * self.b.x + o.b * self.b.y + o.c * self.b.z,
                         o.a * self.c.x + o.b * self.c.y + o.c * self.c.z,
                         Vec3(self.a.dot(o.shift), self.b.dot(o.shift), self.c.dot(o.shift)) + self.shift)

IDENTITY = Transform(Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1), Vec3(0, 0, 0))

class Node:
    id: int
    local: Transform
    world: Transform = IDENTITY
    kids: list[Node] = []

    def animate(self, phase: int, step: f32):
        if self.id % 7 == phase:
            self.local.shift.x = step
            self.local.shift.z = 8 - step
        for k in self.kids: k.animate(phase, step)

    def update(self, parent: Transform):
        self.world = parent @ self.local
        for k in self.kids: k.update(self.world)

    # Where everything ended up, as an int
    def total(self) -> int:
        at = self.world.shift
        return int(at.x + at.y + at.z) + sum(k.total() for k in self.kids)

# One of twelve rotations around an axis, and a shift
def random_transform(r: u64) -> Transform:
    axis, quarter = xs_mod(r, 3), xs_mod(r >> 8, 4)
    c: f32 = 1 if quarter == 0 else -1 if quarter == 2 else 0
    s: f32 = 1 if quarter == 1 else -1 if quarter == 3 else 0
    shift = Vec3(f32(xs_mod(r >> 16, 9)), f32(xs_mod(r >> 24, 9)), f32(xs_mod(r >> 32, 9)))
    if axis == 0: return Transform(Vec3(1, 0, 0), Vec3(0, c, -s), Vec3(0, s, c), shift)
    if axis == 1: return Transform(Vec3(c, 0, s), Vec3(0, 1, 0), Vec3(-s, 0, c), shift)
    return Transform(Vec3(c, -s, 0), Vec3(s, c, 0), Vec3(0, 0, 1), shift)

count = 0

# A node gets its number before its children do.
def build(depth: int, seed: u64) -> Node:
    global count
    r = xs_next(seed)
    node = Node(count, random_transform(r))
    count += 1
    if depth > 0: node.kids = [build(depth - 1, xs_next(r +% u64(i))) for i in range(1 + xs_mod(r >> 40, MAX_KIDS))]
    return node

def main():
    root = build(DEPTH, 12345)
    total = 0
    for frame in range(FRAMES):
        root.animate(frame % 7, f32(frame % 5))
        root.update(IDENTITY)
        total += root.total()
    print(count, total, sep="\n")
