# An object whose list has its header inside of the object, met first through a list of lists of such objects
class Cell:
    neighbors: list[Cell] = []
    maybe: list[Cell?] = []

grid = [[Cell()]]
print(len(grid[0][0].neighbors))
grid[0][0].neighbors.append(Cell())
grid[0][0].maybe.append(None)
grid[0][0].maybe.append(grid[0][0])
rows = [[[c.neighbors for c in row] for row in grid]]
print(len(grid[0][0].neighbors), len(rows[0][0][0]), [m is None for m in grid[0][0].maybe])
