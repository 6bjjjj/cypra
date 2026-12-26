# Numbers in lists and fields that grow until they do not fit: the error comes at the right place, whatever the compiler believes about them.
class Box:
    def __init__(self) -> None:
        self.xs: list[int] = [1, 2, 3, 4]
        self.n = 1
        self.at = 3
def grow(b: Box, rounds: int) -> int:
    for i in range(rounds): b.xs[i & 3] = b.xs[(i + 3) & 3] * 3 + 1
    return b.xs[0]
def count(b: Box, rounds: int) -> int:
    for i in range(rounds): b.n += b.n + 1
    return b.n
def place(b: Box, d: int) -> int:
    total = 0
    for k in (1, -1, 2, -2): total += b.xs[b.at + d + k]
    return total
def show(name: str, f, k: int):
    b = Box()
    try: print(name, k, f(b, k), b.xs[0], b.n)
    except OverflowError as e: print(name, k, "OverflowError", b.xs[0], b.n)
    except IndexError as e: print(name, k, "IndexError", b.xs[0], b.n)
for k in (5, 38, 39, 40, 41, 60): show("grow", grow, k)
for k in (5, 61, 62, 63, 64): show("count", count, k)
for k in (0, -1, -2, -3, -7, 1, 9223372036854775800, -9223372036854775808, 9223372036854775807): show("place", place, k)
