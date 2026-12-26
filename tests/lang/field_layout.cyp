# Fields of all sizes in any order: in memory they are sorted so that no holes remain, which no program can see.
enum Color: Red, Green, Blue

class Base:
    a: u8
    b: int
    c: bool
    d: i32
    name: str
    e: u16
class Middle(Base):
    f: u8
    g: f32
    h: float
    color: Color = Color.Blue
class Last(Middle):
    i: i8 = -5
    pair: (u8, int) = (3, 4)
    j: u64 = 18446744073709551615
    maybe: int? = None
    k: bool = True
    grid: list[int] = [1, 2, 3]
    l: i16 = -300

    def total(self) -> int: return self.a + self.b + self.d + self.e + self.f + self.i + self.pair[0] + self.pair[1] + self.l + sum(self.grid) + (self.maybe or 0)
    def change(self):
        self.a = 255
        self.f = 254
        self.i = -128
        self.k = False
        self.c = True
        self.l = 32767
        self.e = 65535
        self.maybe = 77
        self.color = Color.Green
        self.grid[1] = 50

class Oops(ValueError):
    small: u8
    text: str
    flag: bool
    def __init__(self, small: u8, text: str):
        super().__init__("oops " + text)
        self.small = small
        self.text = text
        self.flag = small > 3

class Generic[T]:
    first: u8
    value: T
    last: u8

def show(x: Base): print(x.a, x.b, x.c, x.d, x.name, x.e)

def main():
    xs = [Last(u8(i), i * 1000, i % 2 == 0, i32(-i), f"n{i}", u16(60000 + i), u8(200 + i), f32(i) / 2, i * 1.5) for i in range(5)]
    for x in xs:
        show(x)
        print(x.f, x.g, x.h, x.color, x.i, x.pair, x.j, x.maybe, x.k, x.grid, x.l, x.total())
    y = xs[3]
    y.change()
    print(y)
    try: raise Oops(7, "text")
    except ValueError as e: print(e)
    try: raise Oops(2, "again")
    except Oops as e: print(e.small, e.text, e.flag, e.message)
    a, b, c = Generic(1, 2.5, 3), Generic(4, "s", 5), Generic(6, u8(7), 8)
    print(a, b, c)
    t = spawn y.total()                  # a copy for another thread
    print(t.join(), y.total())
main()
