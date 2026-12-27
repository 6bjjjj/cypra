# the task changes its own copy of ROWS
ROWS = [[1], [2]]
def work(rows: list[list[int]]) -> int:
    rows.append([3])
    rows[0].append(4)
    return len(rows) + len(ROWS)
def main():
    ts = [spawn work(ROWS) for _ in range(3)]
    print([t.join() for t in ts], len(ROWS), len(ROWS[0]))
main()
