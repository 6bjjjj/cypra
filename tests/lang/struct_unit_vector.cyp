# vectors as in many games: normalize() changes the vector, unit() gives a new one
struct Vec:
    x: float
    y: float
    def length(self) -> float: return (self.x * self.x + self.y * self.y) ** 0.5
    def copy(self) -> Vec: return Vec(self.x, self.y)
    def normalize(self) -> Vec:
        n = self.length()
        self.x /= n
        self.y /= n
        return self
    def unit(self) -> Vec: return self.copy().normalize()
    def __add__(self, o: Vec) -> Vec: return Vec(self.x + o.x, self.y + o.y)
    def __sub__(self, o: Vec) -> Vec: return Vec(self.x - o.x, self.y - o.y)
def center(ps: list[Vec]) -> Vec:
    c = Vec(0.0, 0.0)
    for p in ps: c = c + p
    return c
def main():
    a, b = Vec(1.0, 2.0), Vec(4.0, 6.0)
    print((b - a).unit().x, a.x)
    print(center([a, b]).unit().length())
main()
