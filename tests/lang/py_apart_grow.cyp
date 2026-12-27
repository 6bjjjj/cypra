# Two names for one list that grows: the order of what is appended to it belongs to the program.


def both(xs: list[float], ys: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        xs.append(s)
        ys.append(s + 1.0)


def long(xs: list[float], ys: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j] + len(ys)
        xs.append(s)


def stored(xs: list[float], ys: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        ys[-1] = s
        xs.append(s + 1.0)


def main() -> None:
    m, n = 70, 40
    a = [[float((i * 7 + j * 5) % 11) * 0.25 for j in range(m)] for i in range(n)]
    for same in (False, True):
        for way in range(3):
            xs = [0.5]
            ys = xs if same else [0.25]
            if way == 0:
                both(xs, ys, a, m, n)
            elif way == 1:
                long(xs, ys, a, m, n)
            else:
                stored(xs, ys, a, m, n)
            print(same, way, xs, ys)


main()
