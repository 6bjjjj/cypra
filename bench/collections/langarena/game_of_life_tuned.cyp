# the cells as lists of their fields; the eight neighbours are numbers of cells in one list
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_float

class Grid:
    alive: list[bool]
    next_state: list[bool]
    neighbors: list[u32]                             # eight for each cell

    def __init__(self, w: int, h: int):
        self.alive = [False] * (w * h)
        self.next_state = [False] * (w * h)
        self.neighbors = [u32((y + dy) % h * w + (x + dx) % w) for y in range(h) for x in range(w)
                          for dy in range(-1, 2) for dx in range(-1, 2) if dx != 0 or dy != 0]

    def next_generation(self):
        alive, next_state, neighbors = self.alive, self.next_state, self.neighbors
        for cell in range(len(alive)):
            n = 0
            for k in range(cell * 8, cell * 8 + 8): n += int(alive[neighbors[k]])
            next_state[cell] = n == 3 or (n == 2 and alive[cell])
        for cell in range(len(alive)): alive[cell] = next_state[cell]

class GameOfLife(Benchmark):
    grid: Grid = Grid(0, 0)
    def prepare(self):
        self.grid = Grid(config_i64(self.name, "w"), config_i64(self.name, "h"))
        for cell in range(len(self.grid.alive)): self.grid.alive[cell] = next_float() < 0.1
    def run(self, iteration: int): self.grid.next_generation()
    def checksum(self) -> u32:
        h: u32 = 2166136261                          # FNV
        for alive in self.grid.alive: h = (h ^ u32(alive)) *% 16777619
        return h +% u32(sum(1 for alive in self.grid.alive if alive))

def benchmarks() -> dict[str, Benchmark]: return {"Etc::GameOfLife": GameOfLife()}
if __name__ == "__main__": run_benchmarks(benchmarks())
