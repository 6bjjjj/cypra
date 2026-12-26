# Traits, classes, enums and exhaustive matching.
from math import pi


trait Shape:
    def area(self) -> float
    def describe(self) -> str: return f"{type(self)} with area {self.area():.2f}"


class Circle(Shape):
    r: float
    def area(self): return pi * self.r ** 2


class Rect(Shape):
    w: float
    h: float
    def area(self): return self.w * self.h


enum Result[T]:
    Ok(value: T)
    Err(reason: str)


def parse_shape(text: str) -> Result[Shape]:
    parts = text.split()
    try:
        match parts:
            case ["circle", r]: return Result.Ok(Circle(float(r)))
            case ["rect", w, h]: return Result.Ok(Rect(float(w), float(h)))
            case _: return Result.Err(f"unknown shape: {text!r}")
    except ValueError as e:
        return Result.Err(str(e))


for line in ["circle 2", "rect 3 4", "rect x 4", "star 5"]:
    match parse_shape(line):
        case Ok(shape): print(shape.describe())
        case Err(why): print("error:", why)
