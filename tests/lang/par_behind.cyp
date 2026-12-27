# A parallel loop writes a list that a function which it calls reads as a global variable, or as a part of one. Then its iterations run in order, with the result of the ordinary loop.
# (The functions call themselves, so that the compiler does not put them into the loop, where it would see the variable.)
from dataclasses import dataclass

n = 30000


@dataclass
class P:
    x: float
    y: float


class Box:
    shared = [float(i) for i in range(n)]

    def __init__(self, xs: list[float]):
        self.xs = xs

    def __lt__(self, other: "Box") -> bool:
        return self.xs[7] + DATA[11] < other.xs[3]


DATA = [float(i) for i in range(n)]
GRID = [[float(i) for i in range(n)] for k in range(3)]
BOX = Box([float(i) for i in range(n)])
TABLE = {"a": [float(i) for i in range(n)]}
PAIR = (1, [float(i) for i in range(n)])
PS = [P(float(i), 0.0) for i in range(n)]
OTHER = [2.0] * n


def far(i: int) -> int:
    return (i * 7919 + 13) % n


def data(i: int, d: int) -> float:
    return DATA[i] if d == 0 else data(i, d - 1)


def grid(i: int, d: int) -> float:
    return GRID[1][i] if d == 0 else grid(i, d - 1)


def box(i: int, d: int) -> float:
    return BOX.xs[i] if d == 0 else box(i, d - 1)


def table(i: int, d: int) -> float:
    return TABLE["a"][i] if d == 0 else table(i, d - 1)


def pair(i: int, d: int) -> float:
    return PAIR[1][i] if d == 0 else pair(i, d - 1)


def attribute(i: int, d: int) -> float:
    return Box.shared[i] if d == 0 else attribute(i, d - 1)


def point(i: int, d: int) -> float:
    return PS[i].x if d == 0 else point(i, d - 1)


def two_deep(i: int, d: int) -> float:
    return data(i, 1) * 0.5 if d == 0 else two_deep(i, d - 1)


def by_data(row: list[float]) -> None:
    parallel for i in range(n): row[i] = data(far(i), 2) * 0.5 + 1.0


def by_grid(row: list[float]) -> None:
    parallel for i in range(n): row[i] = grid(far(i), 2) * 0.5 + 1.0


def by_box(row: list[float]) -> None:
    parallel for i in range(n): row[i] = box(far(i), 2) * 0.5 + 1.0


def by_table(row: list[float]) -> None:
    parallel for i in range(n): row[i] = table(far(i), 2) * 0.5 + 1.0


def by_pair(row: list[float]) -> None:
    parallel for i in range(n): row[i] = pair(far(i), 2) * 0.5 + 1.0


def by_attribute(row: list[float]) -> None:
    parallel for i in range(n): row[i] = attribute(far(i), 2) * 0.5 + 1.0


def by_two_deep(row: list[float]) -> None:
    parallel for i in range(n): row[i] = two_deep(far(i), 2) + 1.0


def by_point(ps: list[P]) -> None:
    parallel for i in range(n): ps[i] = P(point(far(i), 2) * 0.5, 1.0)


def ordinary() -> list[float]:
    xs = [float(i) for i in range(n)]
    for i in range(n):
        xs[i] = xs[far(i)] * 0.5 + 1.0
    return xs


def ordinary_points() -> list[float]:
    xs = [float(i) for i in range(n)]
    for i in range(n):
        xs[i] = xs[far(i)] * 0.5
    return xs


def reset(xs: list[float]) -> None:
    for i in range(n):
        xs[i] = float(i)


def main() -> None:
    want = ordinary()
    for turn in range(5):
        reset(DATA)
        by_data(DATA)
        print("data", DATA == want, end=" ")
        reset(DATA)
        by_two_deep(DATA)
        print("two deep", DATA == want, end=" ")
        reset(GRID[1])
        by_grid(GRID[1])
        print("grid", GRID[1] == want, end=" ")
        reset(BOX.xs)
        by_box(BOX.xs)
        print("box", BOX.xs == want, end=" ")
        reset(TABLE["a"])
        by_table(TABLE["a"])
        print("table", TABLE["a"] == want, end=" ")
        reset(PAIR[1])
        by_pair(PAIR[1])
        print("pair", PAIR[1] == want, end=" ")
        reset(Box.shared)
        by_attribute(Box.shared)
        print("attribute", Box.shared == want, end=" ")
        for i in range(n):
            PS[i] = P(float(i), 0.0)
        by_point(PS)
        print("points", [p.x for p in PS] == ordinary_points())
    # another list: all threads work, and the numbers are those from before the loop
    reset(DATA)
    by_data(OTHER)
    print("another list", OTHER == [float(far(i)) * 0.5 + 1.0 for i in range(n)])


main()
