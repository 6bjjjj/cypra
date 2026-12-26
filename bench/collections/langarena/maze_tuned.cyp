# cells are numbers (y * w + x); their kinds and their neighbours lie in two lists
import heapq
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_int

WALL, SPACE, START, FINISH, BORDER, PATH = u8(0), u8(1), u8(2), u8(3), u8(4), u8(5)

@inline
def is_walkable(kind: u8) -> bool: return SPACE <= kind <= FINISH

class Maze:
    w: int
    h: int
    kind: list[u8]
    neighbors: list[i32]                             # four for each cell inside of the border
    start: int
    finish: int

    def __init__(self, w: int, h: int):
        self.w, self.h = max(w, 5), max(h, 5)
        w, h = self.w, self.h
        self.kind = [WALL] * (w * h)
        self.neighbors = [i32(0)] * (4 * w * h)
        self.start, self.finish = w + 1, (h - 2) * w + w - 2
        self.kind[self.start], self.kind[self.finish] = START, FINISH
        for y in range(h):
            for x in range(w):
                c = y * w + x
                if 0 < x < w - 1 and 0 < y < h - 1:
                    self.neighbors[c * 4], self.neighbors[c * 4 + 1], self.neighbors[c * 4 + 2], self.neighbors[c * 4 + 3] = i32(c - w), i32(c + w), i32(c + 1), i32(c - 1)
                    for _ in range(4):               # in a random order
                        i, j = c * 4 + next_int(4), c * 4 + next_int(4)
                        self.neighbors[i], self.neighbors[j] = self.neighbors[j], self.neighbors[i]
                else: self.kind[c] = BORDER

    def walkable_neighbors(self, c: int) -> int:
        if self.kind[c] == BORDER: return 0
        n = 0
        for k in range(c * 4, c * 4 + 4): n += int(is_walkable(self.kind[self.neighbors[k]]))
        return n

    def reset(self):
        for c, kind in enumerate(self.kind):
            if kind == SPACE: self.kind[c] = WALL
        self.kind[self.start], self.kind[self.finish] = START, FINISH

    def dig(self, start: int):
        stack = [i32(start)]
        while stack:
            c = int(stack.pop())
            if self.walkable_neighbors(c) == 1:
                self.kind[c] = SPACE
                for k in range(c * 4, c * 4 + 4):
                    if self.kind[self.neighbors[k]] == WALL: stack.append(self.neighbors[k])

    def ensure_open_finish(self, c: int):
        self.kind[c] = SPACE
        if self.walkable_neighbors(c) > 1: return
        for k in range(c * 4, c * 4 + 4):
            if self.kind[self.neighbors[k]] == WALL: self.ensure_open_finish(self.neighbors[k])

    def generate(self):
        for k in range(self.start * 4, self.start * 4 + 4):
            if self.kind[self.neighbors[k]] == WALL: self.dig(self.neighbors[k])
        for k in range(self.finish * 4, self.finish * 4 + 4):
            if self.kind[self.neighbors[k]] == WALL: self.ensure_open_finish(self.neighbors[k])

    def checksum(self) -> u32:                       # FNV
        h: u32 = 2166136261
        for c, kind in enumerate(self.kind):
            if kind == SPACE: h = (h ^ u32(c % self.w * (c // self.w))) *% 16777619
        return h

class Generator(Benchmark):
    maze: Maze = Maze(5, 5)
    def prepare(self): self.maze = Maze(config_i64(self.name, "w"), config_i64(self.name, "h"))
    def run(self, iteration: int):
        self.maze.reset()
        self.maze.generate()
        self.result = self.result +% u32(self.maze.kind[self.maze.h // 2 * self.maze.w + self.maze.w // 2])
    def checksum(self) -> u32: return self.result +% self.maze.checksum()

class PathFinder(Benchmark):
    maze: Maze = Maze(5, 5)
    path: list[i32] = []
    def prepare(self):
        self.maze = Maze(config_i64(self.name, "w"), config_i64(self.name, "h"))
        self.maze.generate()
    def find(self, start: int, target: int) -> list[i32]: raise NotImplementedError("find")
    def run(self, iteration: int):
        self.path = self.find(self.maze.start, self.maze.finish)
        self.result = self.result +% u32(len(self.path))
    def checksum(self) -> u32:
        if not self.path: return self.result
        middle = int(self.path[len(self.path) // 2])
        return self.result +% u32(middle % self.maze.w * (middle // self.maze.w))

struct Step:
    cell: i32
    parent: i32                                      # index of the step before it

class BFS(PathFinder):
    def find(self, start: int, target: int) -> list[i32]:
        if start == target: return [i32(start)]
        kind, neighbors = self.maze.kind, self.maze.neighbors
        visited = [False] * len(kind)
        steps = [Step(i32(start), -1)]               # the queue, too: the steps are visited in their order
        visited[start] = True
        at = 0
        while at < len(steps):
            c = int(steps[at].cell)
            for k in range(c * 4, c * 4 + 4):
                n = int(neighbors[k])
                if n == target:
                    path = [i32(target)]
                    while at >= 0:
                        path.append(steps[at].cell)
                        at = int(steps[at].parent)
                    path.reverse()
                    return path
                if is_walkable(kind[n]) and not visited[n]:
                    visited[n] = True
                    steps.append(Step(i32(n), i32(at)))
            at += 1
        return []

class AStar(PathFinder):
    def distance(self, a: int, b: int) -> int: return abs(a % self.maze.w - b % self.maze.w) + abs(a // self.maze.w - b // self.maze.w)

    def find(self, start: int, target: int) -> list[i32]:
        if start == target: return [i32(start)]
        kind, neighbors, far = self.maze.kind, self.maze.neighbors, i32(2147483647)
        came_from, g_score, best_f = [i32(-1)] * len(kind), [far] * len(kind), [far] * len(kind)
        g_score[start] = 0
        best_f[start] = i32(self.distance(start, target))
        open = [int(best_f[start]) << 32 | start]    # the estimate above, the cell below: one number that sorts like the pair
        while open:
            at = heapq.heappop(open) & 0xffffffff
            if at == target:
                path: list[i32] = []
                while at != -1:
                    path.append(i32(at))
                    at = int(came_from[at])
                path.reverse()
                return path
            g = int(g_score[at]) + 1
            for k in range(at * 4, at * 4 + 4):
                n = int(neighbors[k])
                if is_walkable(kind[n]) and g < g_score[n]:
                    came_from[n] = i32(at)
                    g_score[n] = i32(g)
                    f = g + self.distance(n, target)
                    if f < best_f[n]:
                        best_f[n] = i32(f)
                        heapq.heappush(open, f << 32 | n)
        return []

def benchmarks() -> dict[str, Benchmark]: return {"Maze::Generator": Generator(), "Maze::BFS": BFS(), "Maze::AStar": AStar()}
if __name__ == "__main__": run_benchmarks(benchmarks())
