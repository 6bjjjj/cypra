# Maze: generates a maze of cells that know their neighbours, and finds the way through it with breadth-first search and with A*
import heapq
from collections import deque
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_int

enum Kind:
    Wall
    Space
    Start
    Finish
    Border
    Path
    def is_walkable(self) -> bool: return self == Kind.Space or self == Kind.Start or self == Kind.Finish

class Cell:
    x: int
    y: int
    kind: Kind = Kind.Wall
    neighbors: list[Cell] = []

    def walkable_neighbors(self) -> int:
        n = 0
        for c in self.neighbors:
            if c.kind.is_walkable(): n += 1
        return n

class Maze:
    w: int
    h: int
    cells: list[list[Cell]]
    start: Cell
    finish: Cell

    def __init__(self, w: int, h: int):
        self.w, self.h = max(w, 5), max(h, 5)
        self.cells = [[Cell(x, y) for x in range(self.w)] for y in range(self.h)]
        self.start = self.cells[1][1]
        self.finish = self.cells[self.h - 2][self.w - 2]
        self.start.kind = Kind.Start
        self.finish.kind = Kind.Finish
        for y, row in enumerate(self.cells):
            for x, cell in enumerate(row):
                if 0 < x < self.w - 1 and 0 < y < self.h - 1:
                    cell.neighbors = [self.cells[y - 1][x], self.cells[y + 1][x], row[x + 1], row[x - 1]]
                    for _ in range(4):               # in a random order
                        i, j = next_int(4), next_int(4)
                        cell.neighbors[i], cell.neighbors[j] = cell.neighbors[j], cell.neighbors[i]
                else: cell.kind = Kind.Border

    def reset(self):
        for row in self.cells:
            for cell in row:
                if cell.kind == Kind.Space: cell.kind = Kind.Wall
        self.start.kind = Kind.Start
        self.finish.kind = Kind.Finish

    def dig(self, start: Cell):
        stack = [start]
        while stack:
            cell = stack.pop()
            if cell.walkable_neighbors() == 1:
                cell.kind = Kind.Space
                for c in cell.neighbors:
                    if c.kind == Kind.Wall: stack.append(c)

    def ensure_open_finish(self, cell: Cell):
        cell.kind = Kind.Space
        if cell.walkable_neighbors() > 1: return
        for c in cell.neighbors:
            if c.kind == Kind.Wall: self.ensure_open_finish(c)

    def generate(self):
        for c in self.start.neighbors:
            if c.kind == Kind.Wall: self.dig(c)
        for c in self.finish.neighbors:
            if c.kind == Kind.Wall: self.ensure_open_finish(c)

    def middle_cell(self) -> Cell: return self.cells[self.h // 2][self.w // 2]

    def checksum(self) -> u32:                       # FNV
        h: u32 = 2166136261
        for row in self.cells:
            for cell in row:
                if cell.kind == Kind.Space: h = (h ^ u32(cell.x * cell.y)) *% 16777619
        return h

def kind_value(kind: Kind) -> u32:
    match kind:
        case Wall: return 0
        case Space: return 1
        case Start: return 2
        case Finish: return 3
        case Border: return 4
        case Path: return 5

class Generator(Benchmark):
    maze: Maze = Maze(5, 5)
    def prepare(self): self.maze = Maze(config_i64(self.name, "w"), config_i64(self.name, "h"))
    def run(self, iteration: int):
        self.maze.reset()
        self.maze.generate()
        self.result = self.result +% kind_value(self.maze.middle_cell().kind)
    def checksum(self) -> u32: return self.result +% self.maze.checksum()

class PathFinder(Benchmark):
    maze: Maze = Maze(5, 5)
    path: list[Cell] = []
    def prepare(self):
        self.maze = Maze(config_i64(self.name, "w"), config_i64(self.name, "h"))
        self.maze.generate()
    def find(self, start: Cell, target: Cell) -> list[Cell]: raise NotImplementedError("find")
    def run(self, iteration: int):
        self.path = self.find(self.maze.start, self.maze.finish)
        self.result = self.result +% u32(len(self.path))
    def checksum(self) -> u32:
        if not self.path: return self.result
        middle = self.path[len(self.path) // 2]
        return self.result +% u32(middle.x * middle.y)

struct Step:
    cell: Cell
    parent: int                                      # index of the step before it

class BFS(PathFinder):
    def find(self, start: Cell, target: Cell) -> list[Cell]:
        if start is target: return [start]
        visited = [[False] * self.maze.w for _ in range(self.maze.h)]
        steps = [Step(start, -1)]
        queue = deque([0])
        visited[start.y][start.x] = True
        while queue:
            at = queue.popleft()
            for c in steps[at].cell.neighbors:
                if c is target:
                    path = [target]
                    while at >= 0:
                        path.append(steps[at].cell)
                        at = steps[at].parent
                    path.reverse()
                    return path
                if c.kind.is_walkable() and not visited[c.y][c.x]:
                    visited[c.y][c.x] = True
                    steps.append(Step(c, at))
                    queue.append(len(steps) - 1)
        return []

def distance(a: Cell, b: Cell) -> int: return abs(a.x - b.x) + abs(a.y - b.y)

class AStar(PathFinder):
    def find(self, start: Cell, target: Cell) -> list[Cell]:
        if start is target: return [start]
        w = self.maze.w
        size, far = w * self.maze.h, 2147483647
        came_from, g_score, best_f = [-1] * size, [far] * size, [far] * size
        first, last = start.y * w + start.x, target.y * w + target.x
        g_score[first] = 0
        best_f[first] = distance(start, target)
        open = [(best_f[first], first)]
        while open:
            _, at = heapq.heappop(open)
            if at == last:
                path: list[Cell] = []
                while at != -1:
                    path.append(self.maze.cells[at // w][at % w])
                    at = came_from[at]
                path.reverse()
                return path
            g = g_score[at] + 1
            for c in self.maze.cells[at // w][at % w].neighbors:
                if not c.kind.is_walkable(): continue
                i = c.y * w + c.x
                if g < g_score[i]:
                    came_from[i] = at
                    g_score[i] = g
                    f = g + distance(c, target)
                    if f < best_f[i]:
                        best_f[i] = f
                        heapq.heappush(open, (f, i))
        return []

def benchmarks() -> dict[str, Benchmark]: return {"Maze::Generator": Generator(), "Maze::BFS": BFS(), "Maze::AStar": AStar()}
if __name__ == "__main__": run_benchmarks(benchmarks())
