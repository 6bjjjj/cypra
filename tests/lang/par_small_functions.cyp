# Small functions that are put into parallel loops bring variables of their own.
class Grid:
    def __init__(self, w: int, h: int):
        self.w = w
        self.cells = [x * 3 % 11 for x in range(w * h)]
    def at(self, x: int, y: int) -> int: return self.cells[y * self.w + x]
def mixed(a: int, b: int) -> int:
    t = a * 3 + b
    a = t % 17
    return a * b
def main():
    g = Grid(40, 30)
    out = [0] * 1200
    rows = [0] * 30
    parallel for y in range(30):
        s = 0
        for x in range(40): s += g.at(39 - x, y) * mixed(x + 1, y)
        rows[y] = s + mixed(y - 1, s % 5)
    parallel for i in range(1200): out[i] = mixed(i // 3, i % 7) + g.at(i % 40, i // 40)
    total = 0
    parallel for i in range(1200): total += mixed(out[i], i)
    print(sum(rows), rows[7], sum(out), out[77], total)
    try:
        parallel for i in range(1300): total += g.at(i % 40, i // 40)
    except IndexError as e: print(e)
main()
