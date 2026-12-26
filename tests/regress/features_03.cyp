# EXPECTED: [[1, 2, 0, 0], [0, 0, 3, 4]]
# ACTUAL:   [[1, 2, 3, 4], [0, 0, 0, 0]]: the loop optimiser hoists rows[self.cur] although the loop assigns self.cur
class M:
    rows: list[list[int]]
    cur: int = 0
    def fill(self):
        for i in range(4):
            self.rows[self.cur][i] = i + 1
            if i == 1: self.cur = 1
m = M([[0] * 4, [0] * 4])
m.fill()
print(m.rows, "expected [[1, 2, 0, 0], [0, 0, 3, 4]]")
