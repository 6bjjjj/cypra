# Matrices in one flat list whose names may stand for the same list: the loops have a kernel, and the kernel may only do the work when what is stored lies apart from what is read.
# The numbers are small whole ones, so that every order of additions gives the same sum and only a wrong order of the rounds can be seen.


def numbers(n: int, seed: int) -> list[float]:
    out: list[float] = []
    x = seed
    for i in range(n):
        x = (x * 1103515245 + 12345) % 2147483648
        out.append(float(x // 65536 % 3 - 1))
    return out


def multiply(c: list[float], a: list[float], b: list[float], n: int) -> None:
    for i in range(n):
        for k in range(n):
            for j in range(n):
                c[i * n + j] += a[i * n + k] * b[k * n + j]


def multiply_kept(c: list[float], a: list[float], b: list[float], n: int) -> None:
    for i in range(n):
        for k in range(n):
            f = a[i * n + k]
            for j in range(n):
                c[i * n + j] = c[i * n + j] + f * b[k * n + j]


def multiply_sums(c: list[float], a: list[float], b: list[float], n: int) -> None:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                s += a[i * n + k] * b[k * n + j]
            c[i * n + j] = s


def turn(c: list[float], a: list[float], n: int) -> None:
    for i in range(n):
        for j in range(n):
            c[j * n + i] = a[i * n + j]


def pieces(m: list[float], to: int, one: int, two: int, n: int) -> None:
    for i in range(n):
        for k in range(n):
            for j in range(n):
                m[to + i * n + j] += m[one + i * n + k] * m[two + k * n + j]


def pieces_sums(m: list[float], to: int, one: int, two: int, n: int) -> None:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                s += m[one + i * n + k] * m[two + k * n + j]
            m[to + i * n + j] = s


def turn_piece(m: list[float], to: int, one: int, n: int) -> None:
    for i in range(n):
        for j in range(n):
            m[to + j * n + i] = m[one + i * n + j]


def mark(x: list[float]) -> str:
    h = 7
    for v in x:
        for ch in str(v):
            h = (h * 31 + ord(ch)) % 1000000007
    return f"{len(x)} {h}"


def pick(all: list[list[float]], i: int) -> list[float]:
    return all[i % len(all)]


class Holder:
    def __init__(self, x: list[float]):
        self.x = x


def main() -> None:
    for n in (3, 8, 9, 17):
        size = n * n
        for kind in range(5):
            # 0: three lists, 1: the result is the first factor, 2: the second one, 3: all are one list, 4: only the factors are one list
            for which in range(4):
                a, b, c = numbers(size, 1), numbers(size, 2), numbers(size, 3)
                if kind == 1:
                    c = a
                elif kind == 2:
                    c = b
                elif kind == 3:
                    a = b = c
                elif kind == 4:
                    b = a
                # values that stay small whole numbers: the products of one list with itself grow, so that only small matrices take part
                if kind == 3 and n > 3 and which != 3:
                    continue
                if which == 0:
                    multiply(c, a, b, n)
                elif which == 1:
                    multiply_kept(c, a, b, n)
                elif which == 2:
                    multiply_sums(c, a, b, n)
                else:
                    turn(c, a, n)
                print(n, kind, which, mark(c), mark(a), mark(b))
        # the same list under names that come from a list of lists and from a field
        lists = [numbers(size, 4), numbers(size, 5), numbers(size, 6)]
        for i in range(4):
            multiply_sums(pick(lists, i), pick(lists, i + i // 3), pick(lists, i + 1), n)
            for x in lists:
                for k in range(size):
                    x[k] = x[k] % 3.0 - 1.0
        h = Holder(lists[0])
        turn(h.x, lists[0], n)
        turn(lists[1], h.x, n)
        print(n, [mark(x) for x in lists])
        # pieces of one list: apart, touching, one over the other by a row, by one number
        for to in (0, size - 1, size, size + 1, 2 * size - n, 2 * size, 3 * size):
            for which in range(3):
                m = numbers(4 * size, 7)
                if which == 0 and to in (0, 2 * size, 3 * size):
                    pieces(m, to, size, 2 * size if to != 2 * size else 0, n)
                elif which == 1:
                    pieces_sums(m, to, size, 2 * size, n)
                elif which == 2:
                    turn_piece(m, to, size, n)
                print(n, to, which, mark(m))


main()
