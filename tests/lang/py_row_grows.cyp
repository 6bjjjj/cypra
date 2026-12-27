def fill(rows: list[list[int]], out: list[int]) -> None:
    for i in range(len(rows)):
        for k in range(4):
            out.append(1)
            rows[i][k] = 5

rows = [[0] * 4 for i in range(12)]
fill(rows, rows[0])
print(rows[0][:4], sum(rows[0]))
