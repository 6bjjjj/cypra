# error: spawned code uses the global variable 'TABLE'
# after the loop the variable still has the last list of TABLE
TABLE = [[1, 2], [3, 4]]
BOARD = [[0, 0], [0, 0]]
def work(k: int) -> int: return sum(sum(r) for r in TABLE) + k
for row in BOARD: row.append(0)
for row in TABLE: print(row)
t = spawn work(1)
row.append(3)
print(t.join())
