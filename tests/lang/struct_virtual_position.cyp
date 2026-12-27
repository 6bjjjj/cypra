struct Vec:
    x: float
    y: float
    def copy(self) -> Vec: return Vec(self.x, self.y)
    def scale(self, k: float) -> Vec:
        self.x *= k
        self.y *= k
        return self
    def doubled(self) -> Vec: return self.copy().scale(2.0)
class Shape:
    def pos(self) -> Vec: return Vec(1.0, 1.0)
class Dot(Shape):
    def pos(self) -> Vec: return Vec(2.0, 3.0)
def main():
    for s in [Shape(), Dot()]: print(s.pos().doubled().x)
main()
