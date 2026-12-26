# None and True for parameters of __init__ without annotation are known in the functions that __init__ calls, as in ordinary functions
def pick(x, z):
    if x is None: return 0
    elif z is not None: return int(z)
    else: return 5
class A:
    q: int
    def __init__(self, x=None, z=None): self.q = pick(x, z)
class Shape:
    sides: list[int]
    def __init__(self, a, b=None, square=False):
        self.sides = [a, a] if square else [a, 1 if b is None else b]
print(A().q, A(1).q, A(1, 2.5).q, A(None, 3).q, A("s", "7").q)
print(Shape(3).sides, Shape(3, 4).sides, Shape(3, square=True).sides)
