from abc import ABC, abstractmethod
import math

class Shape(ABC):
    def __init__(self, name):
        self.name = name

    @abstractmethod
    def area(self):
        """Area of the shape"""

    @abstractmethod
    def perimeter(self):
        pass

    def describe(self):
        return f"{self.name}: {self.area():.2f} {self.perimeter():.2f}"

class Circle(Shape):
    def __init__(self, r):
        super().__init__("circle")
        self.r = r
    def area(self):
        return math.pi * self.r ** 2
    def perimeter(self):
        return 2 * math.pi * self.r

class Square(Shape):
    def __init__(self, s):
        super().__init__("square")
        self.s = s
    def area(self):
        return self.s * self.s
    def perimeter(self):
        return 4 * self.s

for s in [Circle(1), Square(2)]:
    print(s.describe())
try:
    Shape("x")
except TypeError as e:
    print("TypeError:", e)
