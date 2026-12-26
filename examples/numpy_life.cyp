# Conway's game of life on a torus. Runs unchanged with Python and numpy; --time shows the seconds.
import numpy as np
import sys
import time

def step(grid):
    n = np.zeros(grid.shape, dtype=int)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dy != 0 or dx != 0:
                n += np.roll(np.roll(grid, dy, axis=0), dx, axis=1)
    return ((n == 3) | ((grid == 1) & (n == 2))).astype(int)

def show(grid):
    for row in grid:
        print("".join(["#" if c else "." for c in row]))

def main():
    glider = np.array([[0, 1, 0], [0, 0, 1], [1, 1, 1]])
    small = np.zeros((8, 16), dtype=int)
    small[1:4, 1:4] = glider
    small[4:7, 9] = 1
    for t in range(13):
        if t % 4 == 0:
            print("generation", t, "alive", small.sum())
            show(small)
        small = step(small)
    big = np.random.default_rng(3).integers(0, 2, (512, 512))
    start = time.perf_counter()
    alive = [int(big.sum())]
    for t in range(100):
        big = step(big)
        if t % 20 == 19: alive.append(int(big.sum()))
    elapsed = time.perf_counter() - start
    print("alive every 20 generations:", alive)
    print("busiest row", big.sum(axis=1).argmax(), "emptiest column", big.sum(axis=0).argmin())
    if "--time" in sys.argv: print(f"{elapsed:.3f} s")
main()
