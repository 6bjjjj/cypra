# A loop whose body only appends, to the loop variable itself or to a list made before
def grow(rows: list[list[int]], x: int):
    for r in rows: r.append(x)
def main():
    rows: list[list[int]] = [[1], [2, 3], []]
    grow(rows, 7)
    for r in rows: r.append(len(r))
    print(rows)
    r = [5]
    for r in rows: r.append(8)
    print(rows, r)
    out: list[int] = []
    for x in r: out.append(x)
    for i in range(5): out.append(i)
    print(out)
    grid = [[0] * 2 for _ in range(3)]
    for row in grid: row.append(1)
    for i, row in enumerate(grid): row.append(i)
    for row in reversed(grid): row.append(9)
    print(grid)
    names = {"a": [1], "b": [2]}
    for v in names.values(): v.append(3)
    for k, v in names.items(): v.append(len(k))
    print(names)
main()
