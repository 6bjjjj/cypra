# @inline on every kind of function: what cannot be put in the place of its calls stays a function, and nothing changes but the speed
@inline
def add(a: int, b: int) -> int: return a + b
@inline
def twice(x: int) -> int: return add(x, x)
@inline
def fact(n: int) -> int: return 1 if n < 2 else n * fact(n - 1)
@inline
def even(n: int) -> bool: return True if n == 0 else odd(n - 1)
@inline
def odd(n: int) -> bool: return False if n == 0 else even(n - 1)
@inline
def total(xs: list[int]) -> int:
    s = 0
    for x in xs: s += x
    return s
@inline
def number(t: str) -> int:
    try: return int(t)
    except ValueError: return -1
@inline
def checked(n: int) -> int:
    if n < 0: raise ValueError(f"negative: {n}")
    return n
@inline
def count(n: int):
    for i in range(n): yield twice(i)
@inline
def adder(k: int): return lambda x: add(x, k)
class Point:
    x: int
    y: int
    @inline
    def __add__(self, o: Point) -> Point: return Point(add(self.x, o.x), add(self.y, o.y))
    @inline
    def far(self) -> int: return fact(3) * total([self.x, self.y])
# one that would grow without end if every call took its copy
@inline
def a1(x: int) -> int: return add(twice(x), 1) + add(twice(x), 2) + add(twice(x), 3) + add(twice(x), 4)
@inline
def a2(x: int) -> int: return a1(x) + a1(x + 1) + a1(x + 2) + a1(x + 3) + a1(x + 4) + a1(x + 5) + a1(x + 6) + a1(x + 7)
@inline
def a3(x: int) -> int: return a2(x) + a2(x + 1) + a2(x + 2) + a2(x + 3) + a2(x + 4) + a2(x + 5) + a2(x + 6) + a2(x + 7)
@inline
def a4(x: int) -> int: return a3(x) + a3(x + 1) + a3(x + 2) + a3(x + 3) + a3(x + 4) + a3(x + 5) + a3(x + 6) + a3(x + 7)
def main():
    p = Point(1, 2) + Point(3, 4)
    print(add(2, 3), twice(4), fact(10), even(10), odd(7), total([1, 2, 3]), number("12"), number("x"), list(count(4)), adder(5)(6), p.x, p.y, p.far())
    print(a4(1), [f(3) for f in [twice, fact, a1]])
    try: print(checked(1), checked(-1))
    except ValueError as e: print(e)
main()
