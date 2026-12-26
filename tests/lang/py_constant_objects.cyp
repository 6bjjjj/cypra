# Tables of small objects that never change are static data; those that do change must not be
from dataclasses import dataclass

@dataclass
class Vec:
    x: float
    y: float
    def moved(self, d): return Vec(self.x + d, self.y)

@dataclass
class Ball:
    at: Vec
    r: float
    name: str

@dataclass
class Cell:
    n: int
    seen: bool = False

SCENE = [Ball(Vec(-1.0, 0.5), 0.3, "red"), Ball(Vec(0.0, 0.0), 0.8, "a green one with a long name"), Ball(Vec(1.0, -0.5), 0.4, "blue")]
CELLS = [Cell(1), Cell(2), Cell(3)]
PAIRS = [(1, Vec(1.0, 2.0)), (2, Vec(3.0, 4.0))]

def near(x: float) -> str:
    best, who = 1e9, ""
    for b in SCENE:
        d = abs(b.at.x - x) - b.r
        if d < best: best, who = d, b.name
    return who

print([near(x / 2) for x in range(-4, 5)], SCENE[1], len(SCENE), SCENE[-1].at.moved(2.0))
for c in CELLS: c.n += 10
CELLS[1].seen = True
print(CELLS, sum(c.n for c in CELLS))
for k, v in PAIRS: print(k, v, v.moved(k).x)
local = [Vec(1.0, 1.0), Vec(2.0, 2.0)]
local[0] = Vec(9.0, 9.0)
print(local, SCENE == [Ball(Vec(-1.0, 0.5), 0.3, "red")] + SCENE[1:])
