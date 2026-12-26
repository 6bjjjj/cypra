import sys

BOARD = 8

class Piece:
    def __init__(self, color, pos):
        self.color = color
        self.pos = pos
    def moves(self):
        raise NotImplementedError()
    def symbol(self):
        s = type(self).__name__[0]
        return s if self.color == "white" else s.lower()

class Rook(Piece):
    def moves(self):
        r, c = self.pos
        out = []
        for i in range(BOARD):
            if i != c:
                out.append((r, i))
            if i != r:
                out.append((i, c))
        return out

class Knight(Piece):
    DELTAS = [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)]
    def moves(self):
        r, c = self.pos
        return [(r + dr, c + dc) for dr, dc in self.DELTAS if 0 <= r + dr < BOARD and 0 <= c + dc < BOARD]

pieces = [Rook("white", (0, 0)), Knight("black", (7, 1)), Knight("white", (3, 3))]
for p in pieces:
    print(p.symbol(), p.pos, len(p.moves()), sorted(p.moves())[:3])

def show(pieces):
    grid = [["." for _ in range(BOARD)] for _ in range(BOARD)]
    for p in pieces:
        r, c = p.pos
        grid[r][c] = p.symbol()
    for row in grid:
        print(" ".join(row))
show(pieces)

def queens(n):
    solutions = []
    def place(row, cols, d1, d2, board):
        if row == n:
            solutions.append(board[:])
            return
        for c in range(n):
            if c in cols or row + c in d1 or row - c in d2:
                continue
            place(row + 1, cols | {c}, d1 | {row + c}, d2 | {row - c}, board + [c])
    place(0, set(), set(), set(), [])
    return solutions
sols = queens(6)
print(len(sols), sols[0])
def hanoi(n, a="A", b="B", c="C"):
    if n == 0:
        return 0
    return hanoi(n - 1, a, c, b) + 1 + hanoi(n - 1, c, b, a)
print(hanoi(10))
def life(cells):
    counts = {}
    for (x, y) in cells:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if dx or dy:
                    key = (x + dx, y + dy)
                    counts[key] = counts.get(key, 0) + 1
    return {k for k, v in counts.items() if v == 3 or (v == 2 and k in cells)}
cells = {(1, 0), (1, 1), (1, 2)}
for _ in range(3):
    cells = life(cells)
    print(sorted(cells))
