import numpy as np

def life_step_1(X):
    """Game of life step using generator expressions"""
    nbrs_count = sum(np.roll(np.roll(X, i, 0), j, 1)
                     for i in (-1, 0, 1) for j in (-1, 0, 1)
                     if (i != 0 or j != 0))
    return (nbrs_count == 3) | (X & (nbrs_count == 2))

def iterate(Z):
    # Count neighbours
    N = (Z[0:-2, 0:-2] + Z[0:-2, 1:-1] + Z[0:-2, 2:] +
         Z[1:-1, 0:-2]                + Z[1:-1, 2:] +
         Z[2:  , 0:-2] + Z[2:  , 1:-1] + Z[2:  , 2:])
    # Apply rules
    birth = (N == 3) & (Z[1:-1, 1:-1] == 0)
    survive = ((N == 2) | (N == 3)) & (Z[1:-1, 1:-1] == 1)
    Z[...] = 0
    Z[1:-1, 1:-1][birth | survive] = 1
    return Z

glider = np.array([[0, 1, 0], [0, 0, 1], [1, 1, 1]])
grid = np.zeros((8, 8), dtype=int)
grid[:3, :3] = glider
for gen in range(4):
    grid = iterate(grid)
for row in grid:
    print("".join("#" if c else "." for c in row))
np.random.seed(5)
Z = np.random.randint(0, 2, (20, 20))
for i in range(10): Z = iterate(Z)
print(Z.sum())
b = np.zeros((6, 6), dtype=bool)
b[1:4, 2] = True
c = life_step_1(b)
print(c.astype(int))
