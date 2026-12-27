# error: spawned code uses the global variable 'TABLE'
# after the loop, `row` is still the last list of TABLE
TABLE = [[1, 2], [3, 4]]
BOARD = [[0, 0], [0, 0]]
def work(k: int) -> int: return sum(sum(r) for r in TABLE) + k
def main():
    t = spawn work(1)
    row = BOARD[0]
    for k in range(2):
        row.append(k)
        for row in TABLE: print(row)
    print(t.join())
main()
