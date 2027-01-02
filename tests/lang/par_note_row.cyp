# the loop writes a row of a table that it reads, too: it runs in order, says so once, and gives the result of the ordinary loop
GRID = [[1, 2, 3, 4], [5, 6, 7, 8]]
def total() -> int: return sum(GRID[0])
def fill(row: list[int]):
    parallel for i in range(4):
        row[i] = total() + i
def beside(row: list[int], grid: list[list[int]]):
    parallel for i in range(4):
        row[i] = grid[0][3 - i] * 2
for _ in range(3): fill(GRID[0])
print(GRID[0])
beside(GRID[0], GRID)
print(GRID[0])
own = [0] * 4
fill(own)
beside(own, GRID)
print(own)
