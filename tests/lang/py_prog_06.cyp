class Shape:
    count = 0
    def __init__(self, name):
        self.name = name
        Shape.count += 1
    def area(self):
        raise NotImplementedError
    def describe(self):
        return f"{self.name} with area {self.area():.2f}"
    def __repr__(self):
        return f"{type(self).__name__}({self.name!r})"

class Circle(Shape):
    PI = 3.14159
    def __init__(self, r):
        super().__init__("circle")
        self.r = r
    def area(self):
        return self.PI * self.r ** 2

class Rect(Shape):
    def __init__(self, w, h):
        super().__init__("rect")
        self.w, self.h = w, h
    def area(self):
        return self.w * self.h
    @classmethod
    def square(cls, s):
        return cls(s, s)
    @staticmethod
    def is_valid(w, h):
        return w > 0 and h > 0

shapes = [Circle(2), Rect(3, 4), Rect.square(5)]
for s in shapes:
    print(s.describe())
print(Shape.count, shapes)
print(Rect.is_valid(1, -1))
print(isinstance(shapes[0], Circle), isinstance(shapes[1], Shape))
total = 0
for s in shapes:
    total += s.area()
print(round(total, 3))
shapes.sort(key=lambda s: s.area())
print([s.name for s in shapes])
