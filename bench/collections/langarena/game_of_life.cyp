# Etc::GameOfLife: every cell is an object that knows its eight neighbours
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_float

class Cell:
    alive: bool = False
    next_state: bool = False
    neighbors: list[Cell] = []

    def compute_next_state(self):
        n = 0
        for cell in self.neighbors:
            if cell.alive: n += 1
        self.next_state = n == 2 or n == 3 if self.alive else n == 3

    def update(self): self.alive = self.next_state

class Grid:
    cells: list[list[Cell]]

    def __init__(self, w: int, h: int):
        self.cells = [[Cell() for _ in range(w)] for _ in range(h)]
        for y in range(h):
            for x in range(w):
                for dy in range(-1, 2):
                    for dx in range(-1, 2):
                        if dx != 0 or dy != 0: self.cells[y][x].neighbors.append(self.cells[(y + dy) % h][(x + dx) % w])

    def next_generation(self):
        for row in self.cells:
            for cell in row: cell.compute_next_state()
        for row in self.cells:
            for cell in row: cell.update()

    def count_alive(self) -> int: return sum(1 for row in self.cells for cell in row if cell.alive)

    def compute_hash(self) -> u32:                   # FNV
        h: u32 = 2166136261
        for row in self.cells:
            for cell in row: h = (h ^ u32(cell.alive)) *% 16777619
        return h

class GameOfLife(Benchmark):
    grid: Grid = Grid(0, 0)
    def prepare(self):
        self.grid = Grid(config_i64(self.name, "w"), config_i64(self.name, "h"))
        for row in self.grid.cells:
            for cell in row:
                if next_float() < 0.1: cell.alive = True
    def run(self, iteration: int): self.grid.next_generation()
    def checksum(self) -> u32: return self.grid.compute_hash() +% u32(self.grid.count_alive())

def benchmarks() -> dict[str, Benchmark]: return {"Etc::GameOfLife": GameOfLife()}
if __name__ == "__main__": run_benchmarks(benchmarks())
