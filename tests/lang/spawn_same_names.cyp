# one name for the lists of a table that a task reads, and later for lists that change
TABLE = [[1, 2], [3, 4]]
BOARD = [[0, 0], [0, 0]]
def work(k: int) -> int: return sum(sum(r) for r in TABLE) + k
for row in TABLE: print(row)
t = spawn work(1)
for row in BOARD: row[0] = 5
def main():
    u = spawn work(2)
    for r in TABLE: print(len(r))
    for r in BOARD: r.append(1)
    cur = TABLE[0]
    print(len(cur))
    cur = BOARD[0]
    cur.append(2)
    print(u.join(), BOARD)
main()
print(t.join())
