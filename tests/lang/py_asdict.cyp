from dataclasses import dataclass, field, asdict, replace, astuple
import json
@dataclass
class Point:
    x: int
    y: int
@dataclass
class Person:
    name: str
    age: int = 3
    tags: list[str] = field(default_factory=list)
    home: Point = field(default_factory=lambda: Point(1, 2))
    path: list[Point] = field(default_factory=list)
p = Person("Ali")
p.tags.append("a")
p.path.append(Point(5, 6))
print(p)
print(asdict(p), asdict(p)["home"]["x"] + 1)
print(replace(p, age=5).age, astuple(Point(1, 2)), asdict(Point(3, 4)), json.dumps(asdict(p)))
class Car:
    def __init__(self, make, year):
        self.make = make
        self.year = year
c = Car("VW", 1999)
print(vars(c), c.__dict__, sorted(vars(c)), vars(c)["year"] + 1)
for k, v in vars(c).items(): print(k, v)
