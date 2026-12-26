import sys

class Matrix:
    def __init__(self, rows):
        self.rows = [list(r) for r in rows]
        self.n = len(rows)
        self.m = len(rows[0])

    def __getitem__(self, idx):
        i, j = idx
        return self.rows[i][j]

    def __setitem__(self, idx, value):
        i, j = idx
        self.rows[i][j] = value

    def __add__(self, other):
        return Matrix([[a + b for a, b in zip(r1, r2)] for r1, r2 in zip(self.rows, other.rows)])

    def __mul__(self, other):
        if isinstance(other, Matrix):
            cols = list(zip(*other.rows))
            return Matrix([[sum(a * b for a, b in zip(row, col)) for col in cols] for row in self.rows])
        return Matrix([[x * other for x in row] for row in self.rows])

    def __rmul__(self, k):
        return self * k

    def __eq__(self, other):
        return self.rows == other.rows

    def __repr__(self):
        return "\n".join(" ".join(str(x) for x in row) for row in self.rows)

    def transpose(self):
        return Matrix([list(c) for c in zip(*self.rows)])

a = Matrix([[1, 2], [3, 4]])
b = Matrix([[0, 1], [1, 0]])
print(a + b)
print(a * b)
print(2 * a)
print(a[1, 0], a == a, a == b)
a[0, 0] = 10
print(a.transpose())

class Fraction:
    def __init__(self, num, den=1):
        g = self._gcd(num, den)
        self.num = num // g
        self.den = den // g

    @staticmethod
    def _gcd(a, b):
        while b:
            a, b = b, a % b
        return abs(a)

    def __add__(self, o):
        return Fraction(self.num * o.den + o.num * self.den, self.den * o.den)

    def __lt__(self, o):
        return self.num * o.den < o.num * self.den

    def __float__(self):
        return self.num / self.den

    def __str__(self):
        return f"{self.num}/{self.den}"

    def __repr__(self):
        return f"Fraction({self.num}, {self.den})"

fs = [Fraction(1, 2), Fraction(1, 3), Fraction(3, 4)]
total = Fraction(0)
for f in fs:
    total = total + f
print(total, float(total), sorted(fs), min(fs))
