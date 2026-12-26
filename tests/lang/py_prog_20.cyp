import math

class Vector:
    __slots__ = ("x", "y")
    def __init__(self, x=0, y=0):
        self.x = x
        self.y = y
    def __add__(self, o):
        return Vector(self.x + o.x, self.y + o.y)
    def __sub__(self, o):
        return Vector(self.x - o.x, self.y - o.y)
    def __mul__(self, k):
        if isinstance(k, Vector):
            return self.x * k.x + self.y * k.y
        return Vector(self.x * k, self.y * k)
    __rmul__ = __mul__
    def __neg__(self):
        return Vector(-self.x, -self.y)
    def __abs__(self):
        return math.hypot(self.x, self.y)
    def __bool__(self):
        return bool(self.x or self.y)
    def __eq__(self, o):
        return isinstance(o, Vector) and self.x == o.x and self.y == o.y
    def __hash__(self):
        return hash((self.x, self.y))
    def __iter__(self):
        yield self.x
        yield self.y
    def __getitem__(self, i):
        return [self.x, self.y][i]
    def __repr__(self):
        return f"Vector({self.x}, {self.y})"
    def __iadd__(self, o):
        self.x += o.x
        self.y += o.y
        return self

a = Vector(1, 2)
b = Vector(3, 4)
print(a + b, b - a, a * 3, 3 * a, a * b, -a, abs(b), bool(Vector()), a == Vector(1, 2), a != b)
x, y = b
print(x, y, list(a), b[1], {a: "a"}[Vector(1, 2)])
a += b
print(a, sum([v.x for v in (a, b)]), max([a, b], key=abs))

class Temperature:
    def __init__(self, celsius):
        self._c = celsius
    @property
    def fahrenheit(self):
        return self._c * 9 / 5 + 32
    @fahrenheit.setter
    def fahrenheit(self, f):
        self._c = (f - 32) * 5 / 9
    @property
    def celsius(self):
        return self._c
    def __lt__(self, other):
        return self._c < other._c
    def __format__(self, spec):
        return format(self._c, spec) + "C"
t = Temperature(25)
print(t.fahrenheit)
t.fahrenheit = 212
print(t.celsius, f"{t:.1f}", Temperature(1) < Temperature(2), sorted([Temperature(5), Temperature(3)])[0].celsius == 3)

class Polynomial:
    def __init__(self, *coeffs):
        self.coeffs = list(coeffs)
    def __call__(self, x):
        r = 0
        for c in self.coeffs:
            r = r * x + c
        return r
    def __len__(self):
        return len(self.coeffs)
    def __str__(self):
        terms = []
        n = len(self.coeffs) - 1
        for i, c in enumerate(self.coeffs):
            p = n - i
            if c == 0:
                continue
            if p == 0:
                terms.append(str(c))
            elif p == 1:
                terms.append(f"{c}x")
            else:
                terms.append(f"{c}x^{p}")
        return " + ".join(terms)
p = Polynomial(1, 0, -2, 5)
print(p, p(2), len(p), [p(i) for i in range(3)])
