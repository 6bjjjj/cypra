# A later argument of zip() may make the list of rows longer whose row the loop walks over
def more(rows: list[list[int]], n: int) -> list[int]:
    for k in range(n):
        rows.append([k, k + 1])
    return [900 + k for k in range(n + 2)]

def main() -> None:
    rows: list[list[int]] = []
    for k in range(3):
        rows.append([k])
    rows[0].append(5)
    for row, y in zip(rows, more(rows, 30)):
        row.append(y)
    print(len(rows), sum(len(row) for row in rows), sum(row[-1] for row in rows))
    print(rows[0], rows[1], rows[2], rows[3], rows[31], rows[32])
    for i, row in enumerate(rows, len(more(rows, 50))):
        row.append(i)
    print(len(rows), sum(len(row) for row in rows), rows[0], rows[82])
main()
