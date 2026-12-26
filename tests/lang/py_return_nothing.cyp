# `return f(x)` where f returns nothing: it gives None, whatever the other ways of the function do
def put(out: list[int], n: int):
    out.append(n)
def bare_first(n: int, out: list[int]):
    if n > 5: return
    if n < 0: return put(out, n)
    out.append(100)
def none_last(n: int, out: list[int]):
    if n < 0: return put(out, n)
    return None
def none_first(n: int, out: list[int]):
    if n < 0: return None
    return put(out, n)
def with_value(n: int, out: list[int]):
    if n == 0: return put(out, n)
    if n == 1: return
    return n * 2
def with_text(n: int):
    if n > 2: return print("more than two")
    return "small"
def annotated(n: int, out: list[int]) -> None:
    if n < 0: return put(out, n)
    if n > 5: return
    out.append(200)
class Node:
    def __init__(self, n: int, next):
        self.n = n
        self.next: Node | None = next
    def walk(self, out: list[int]):
        put(out, self.n)
        if self.next is None: return
        return self.next.walk(out)
class Loud(Node):
    def walk(self, out: list[int]):
        if self.n > 100: return None
        put(out, -self.n)
        return super().walk(out)
def closure(n: int, out: list[int]):
    def inner(k: int):
        if k == 0: return
        return put(out, k)
    if n > 3: return inner(n)
    inner(0)
    return inner(-n)
def in_loop(xs: list[int], out: list[int]):
    for x in xs:
        if x > 2: return put(out, x)
        try:
            if x == 2: return put(out, 20)
        finally:
            put(out, 0)
    return

out: list[int] = []
for n in (-1, 3, 9): bare_first(n, out)
none_last(-2, out)
none_last(2, out)
none_first(-3, out)
none_first(3, out)
print(out)
print([with_value(n, out) for n in range(4)])
r = with_value(0, out)
print(r is None, with_value(5, out) == 10, with_text(1), with_text(3))
for n in (-7, 0, 7): annotated(n, out)
Node(1, Node(2, Loud(3, None))).walk(out)
Loud(101, None).walk(out)
closure(1, out)
closure(8, out)
in_loop([1, 2, 3], out)
in_loop([3], out)
in_loop([], out)
print(out)
# functions that call themselves or one another and return nothing in the end
def count_down(n: int, out: list[int]):
    if n == 0: return
    out.append(n)
    return count_down(n - 1, out)
def even(n: int, out: list[int]):
    if n == 0: return
    out.append(n)
    return odd(n - 1, out)
def odd(n: int, out: list[int]):
    if n == 0: return None
    out.append(-n)
    return even(n - 1, out)
class Tree:
    def __init__(self, n: int, l=None, r=None):
        self.n, self.l, self.r = n, l, r
def visit(t, out: list[int]):
    if t is None: return
    visit(t.l, out)
    out.append(t.n)
    return visit(t.r, out)
class Shape:
    def draw(self, n: int, out: list[int]):
        if n == 0: return
        out.append(n)
        return self.draw(n - 1, out)
class Round(Shape):
    def draw(self, n: int, out: list[int]):
        out.append(-n)
        return super().draw(n, out)
class Empty(Shape):
    def draw(self, n: int, out: list[int]): out.append(0)
class Plain:
    def f(self, out: list[int]): out.append(1)
class Careful(Plain):
    def f(self, out: list[int]):
        if len(out) > 3: return None
        return super().f(out)
class Finder:
    def find(self, n: int):
        if n < 0: return
        if n == 3: return n * 100
        return self.find(n - 1)

o: list[int] = []
count_down(3, o)
even(4, o)
visit(Tree(2, Tree(1), Tree(3)), o)
print(o, count_down(1, o), even(1, o))
o = []
shapes: list[Shape] = [Shape(), Round(), Empty()]
for s in shapes: s.draw(2, o)
print(o)
o = []
plains: list[Plain] = [Plain(), Careful(), Careful(), Careful(), Plain()]
for p in plains: p.f(o)
print(o)
print(Finder().find(5), Finder().find(2))
