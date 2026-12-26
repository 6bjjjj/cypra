def matmul(a, b):
    n, m, p = len(a), len(b), len(b[0])
    out = [[0] * p for _ in range(n)]
    for i in range(n):
        for j in range(p):
            for k in range(m):
                out[i][j] += a[i][k] * b[k][j]
    return out

def transpose(m):
    return [list(row) for row in zip(*m)]

def identity(n):
    return [[1 if i == j else 0 for j in range(n)] for i in range(n)]

def det(m):
    if len(m) == 1:
        return m[0][0]
    total = 0
    for c in range(len(m)):
        minor = [row[:c] + row[c + 1:] for row in m[1:]]
        total += (-1) ** c * m[0][c] * det(minor)
    return total

a = [[1, 2, 3], [4, 5, 6], [7, 8, 10]]
print(matmul(a, identity(3)) == a)
print(transpose(a))
print(det(a))
for row in a:
    print(" ".join(f"{x:4d}" for x in row))
spiral = []
m = [row[:] for row in a]
while m:
    spiral += m.pop(0)
    m = [list(r) for r in zip(*m)][::-1]
print(spiral)
print(max(max(r) for r in a), min(map(min, a)), sum(map(sum, a)))
grid = [["."] * 5 for _ in range(3)]
grid[1][2] = "#"
print("\n".join("".join(r) for r in grid))
print([a[i][i] for i in range(3)], [r[-1] for r in a])
flat = [x for r in a for x in r]
print(flat, flat[::2])
print(list(zip(*a)))
