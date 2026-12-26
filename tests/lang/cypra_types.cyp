struct Vec2:
    x: float
    y: float
    def __add__(self, o: Vec2) -> Vec2: return Vec2(self.x + o.x, self.y + o.y)
    def scale(self, k: float):
        self.x *= k
        self.y *= k
    def len2(self) -> float: return self.x ** 2 + self.y ** 2
p = Vec2(1, 2)
q = p
q.x = 10
print(p, q, p + q, p == Vec2(1, 2), p.len2())
p.scale(2)
print(p)
ps = [Vec2(i, i) for i in range(3)]
ps[1].x = 50
ps[2].scale(3)
print(ps)

enum Expr:
    Num(value: int)
    Add(left: Expr, right: Expr)
    Mul(left: Expr, right: Expr)
    Neg(e: Expr)
    Zero
    def eval(self) -> int:
        match self:
            case Num(v): return v
            case Add(l, r): return l.eval() + r.eval()
            case Mul(l, r): return l.eval() * r.eval()
            case Neg(e): return -e.eval()
            case Zero: return 0
e = Expr.Add(Expr.Num(2), Expr.Mul(Expr.Num(3), Expr.Neg(Expr.Num(4))))
print(e.eval(), e, Expr.Zero, e == e, Expr.Num(1) == Expr.Num(1))

enum Color: Red, Green, Blue
c = Color.Green
print(c, c == Color.Green, c == Color.Red)
match c:
    case Red: print("r")
    case Green | Blue: print("g or b")

trait Shape:
    def area(self) -> float
    def describe(self): return f"area {self.area():.2f}"
class Circle(Shape):
    r: float
    def area(self): return 3.14159 * self.r ** 2
class Sq(Shape):
    side: float
    def area(self): return self.side ** 2
    def describe(self): return "square " + super().describe()
shapes: list[Shape] = [Circle(1), Sq(2)]
for s in shapes:
    print(s.describe(), s)
print(sum(s.area() for s in shapes))

class Node:
    val: int
    next: Node? = None
head: Node? = None
for i in range(3):
    head = Node(i, head)
cur = head
while cur:
    print(cur.val, end=" ")
    cur = cur.next
print()
def find(n: Node?, v: int) -> Node?:
    while n is not None:
        if n.val == v: return n
        n = n.next
    return None
r = find(head, 1)
print(r!.val, find(head, 9) is None, find(head, 9)?.val ?? -1, find(head, 2)?.val)

class Stack[T]:
    items: list[T]
    def push(self, x: T): self.items.append(x)
    def pop(self) -> T?: return self.items.pop() if self.items else None
s1 = Stack[int]([])
s1.push(5)
print(s1.pop(), s1.pop(), s1)
s2 = Stack([1.5])
s2.push(2)
print(s2)
def clamp[T](x: T, lo: T, hi: T) -> T: return max(lo, min(x, hi))
print(clamp(5, 1, 3), clamp(0.5, 1, 3), clamp("m", "a", "f"))
def compose(f: fn(int) -> int, g: fn(int) -> int) -> fn(int) -> int:
    return lambda x: g(f(x))
print(compose(lambda x: x + 1, lambda x: x * 10)(4))
ops: dict[str, fn(int, int) -> int] = {"+": lambda a, b: a + b, "max": lambda a, b: max(a, b)}
print(ops["+"](2, 3), ops["max"](2, 3))
b: u8 = 250
print(b + 5, u8(3) * 2, 200 + int(b), 0xFFFFFFFF *% 0xFFFFFFFF)
try:
    print(b + 10)
except OverflowError as e:
    print("overflow:", e)
try:
    print(9223372036854775807 + len("a"))
except OverflowError:
    print("int overflow")
data = b"abc\x00"
print(data, len(data), data[0], "héllo".encode(), "héllo".encode().decode())
match (1, "x"):
    case (0, _): print("zero")
    case (n, "x") if n > 0: print("pos", n)
    case _: print("other")
match [1, 2, 3, 4]:
    case []: print("empty")
    case [a, *rest]: print(a, rest)
first, *mid, last = [1, 2, 3, 4]
print(first, mid, last)
def opt(x=None):
    return "none" if x is None else f"got {x}"
print(opt(), opt(3))
def total(*xs: int) -> int: return sum(xs)
print(total(), total(1, 2, 3), total(*[4, 5]))
x = "5"
x = int(x) + 1
print(x, type(x))
nums = [1, 2, 3]
if (n := len(nums)) > 2: print("n", n)
d: dict[str, list[int]] = {}
for w in ["a", "b", "a"]:
    d.setdefault(w, []).append(len(d))
print(d)
grid = [[0] * 3 for _ in range(2)]
grid[1][2] = 7
print(grid)
print(max([3, 1, 2], key=lambda x: -x), min(["bb", "a"], key=len))
print({(1, 2): "t"}[(1, 2)], {Vec2(1, 2): 1}[Vec2(1, 2)])
