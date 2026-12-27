# Tasks read constant tables while the program changes other objects of the same types: nothing here is shared, so all of it is accepted.
class Node:
    def __init__(self, name: str, kids: list[int]):
        self.name = name
        self.kids = kids
class Shape:
    def corners(self) -> list[list[int]]: return [[0, 0]]
class Square(Shape):
    def corners(self) -> list[list[int]]: return [[0, 0], [0, 1], [1, 1], [1, 0]]
def grid(w: int, h: int) -> list[list[int]]: return [[0] * w for _ in range(h)]
def total(rows: list[list[int]]) -> int:
    n = 0
    for r in rows:
        for x in r: n += x
    return n
def first(rows: list[list[int]]) -> list[int]: return rows[0]
def show(rows: list[list[int]]) -> str: return "|".join(" ".join(str(x) for x in r) for r in rows)

STEPS = [[0, 1], [1, 0], [0, -1], [-1, 0]]
NAMED = {"up": [0, 1], "down": [0, -1]}
MADE = grid(3, 2)
SQUARES = [[i * j for j in range(4)] for i in range(4)]
NODES = [Node("a", [1, 2]), Node("b", [3])]
CORNERS = Square().corners()
LEFT, RIGHT = [[1], [2]], [[3], [4]]
PAIRS = [(1, [2, 3]), (4, [5])]
BOARD = grid(5, 5)
LOG: list[list[int]] = []
SEEN: dict[str, list[int]] = {}
LIVE = [Node("x", [0])]

def work(k: int) -> int:
    n = 0
    for s in STEPS: n += s[0] * 2 + s[1] * k
    for row in SQUARES: n += sum(row)
    n += NAMED["up"][1] + len(first(STEPS)) + total(MADE) + total(SQUARES) + total(CORNERS) + LEFT[1][0] + RIGHT[0][0]
    n += sum(len(x.kids) for x in NODES) + sum(b[0] for _, b in PAIRS) + len(show(SQUARES))
    best = max(SQUARES, key=lambda r: r[3])
    return n + best[3]

def main():
    ts = [spawn work(k) for k in range(4)]
    for i in range(200):
        BOARD[i % 5][i % 5] += 1
        LOG.append([i])
        LOG[0].append(i)
        SEEN["a"] = [i]
        SEEN["a"].append(i)
        LIVE[0].kids.append(i)
        LIVE.append(Node("y", [i]))
    print([t.join() for t in ts], total(BOARD), len(LOG), len(first(LOG)), len(LIVE), show(BOARD)[:9])
main()
