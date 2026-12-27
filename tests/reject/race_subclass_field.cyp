# error: spawned code uses the global variable 'SIDES'
# the list lies in a field that only the subclass has
class Shape:
    def area(self) -> int: return 0
class Many(Shape):
    def __init__(self, sides: list[int]): self.sides = sides
    def area(self) -> int:
        self.sides.append(1)
        return len(self.sides)
SIDES = [1, 2]
def work() -> int: return sum(SIDES)
def main():
    all: list[Shape] = [Shape(), Many(SIDES)]
    t = spawn work()
    n = 0
    for s in all: n += s.area()
    print(t.join(), n)
main()
