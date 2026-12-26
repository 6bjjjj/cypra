# the only thing that is left of a list is the address of its elements, moved by an offset
def make(n: int) -> list[int]: return [i * 3 + 1 for i in range(n)]
def f(n: int, k: int) -> int:
    a = make(n)
    s = 0
    for i in range(500, n): s += len(str(a[i - k]) + "x") + a[i - k]
    return s
def g(n: int, k: int) -> int:
    a = make(n)
    s = 0
    for i in range(0, 40): s += len(str(a[i + k]) + "x") + a[i + k]
    return s
def h(n: int, k: int) -> int:
    rows = [make(n) for _ in range(3)]
    s = 0
    for r in range(3):
        for i in range(500, n): s += len(str(rows[r][i - k]) + "yy") + rows[r][i - k]
    return s
print(f(600, 490), g(600, 550), h(560, 495))
