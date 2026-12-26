# Lists that only their function knows, around the number of elements that have room on the C stack: shorter, exactly as long, and longer by one
from dataclasses import dataclass

@dataclass
class Cell:
    x: int
    level: int
    done: bool

# the way down through a tree of 2 ** levels nodes: the list holds about two cells for each level
def walk(levels: int, stop: int) -> (int, int, int):
    stack = [Cell(1, levels, False)]
    seen, most, total = 0, 1, 0
    while stack:
        most = max(most, len(stack))
        z = stack.pop()
        seen += 1
        total += z.x % 1000 * (seen % 7)
        if seen == stop: break
        if z.level == 0: continue
        if z.done: stack.append(Cell(2 * z.x + 1, z.level - 1, False))
        else:
            stack.append(Cell(z.x, z.level, True))
            stack.append(Cell(2 * z.x, z.level - 1, False))
    return seen, most, total

def ints(n: int) -> int:
    xs: list[int] = []
    for i in range(n): xs.append(i * i)
    ys = [7]
    for i in range(n): ys.append(xs[n - 1 - i] - ys[-1])
    xs.clear()
    for i in range(n // 2): xs.append(-i)
    return sum(xs) + sum(ys) + len(xs) * 1000 + len(ys)

def octets(n: int) -> str:
    b = bytearray()
    for i in range(n): b.append(97 + i % 26)
    b.append(33)
    return b.decode()

def words(n: int) -> str:
    out: list[str] = []
    for i in range(n): out.append("w" + str(i))
    while len(out) > 40: out.pop()
    out.append("end")
    return " ".join(out)

def rows(n: int) -> list[list[int]]:
    out: list[list[int]] = []
    for i in range(n):
        row: list[int] = []
        for k in range(i % 70): row.append(i ^ k)
        out.append(row)
    return out

# the next round uses the memory of the last one again, and an exception leaves in the middle
def rounds(lengths: list[int]) -> int:
    total = 0
    for n in lengths:
        xs: list[int] = []
        try:
            for i in range(n):
                xs.append(i)
                if i == 65: raise ValueError("65")
        except ValueError: total += len(xs) * 10000
        total += sum(xs) + len(xs)
    return total

for levels in (0, 1, 5, 9, 10, 11, 12, 14): print(levels, walk(levels, -1))
for stop in (1, 2, 19, 20, 21, 22, 23, 40): print(stop, walk(30, stop))
print(walk(60, 63), walk(61, 90))
for n in (0, 1, 14, 15, 16, 62, 63, 64, 65, 66, 127, 128, 129, 1000): print(n, ints(n), ints(n) == ints(n))
for n in (0, 119, 120, 121, 510, 511, 512, 513, 960, 5000):
    t = octets(n)
    print(n, len(t), t[:3], t[-3:], hash(t) == hash(octets(n)))
for n in (0, 7, 8, 31, 32, 33, 64, 65, 300): print(n, words(n)[-20:])
r = rows(300)
print(len(r), sum(map(len, r)), sum(map(sum, r)), r[69][-3:], r[139][:3])
print(rounds([1, 64, 3, 65, 66, 70, 2, 200, 0, 63]))
