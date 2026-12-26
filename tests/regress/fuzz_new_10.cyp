# wrong-result: order in which arguments with side effects are evaluated
# expected (CPython):  1 2 3 | 2 1 set | 1 2 | 1 2 4 3 3 |
# happens: every group in another order
def T(k: int, x: int) -> int:
    print(k, end=" ")
    return x
class C:
    v: int
    def m(self, a: int, b: int = 3) -> int: return a - b
    def __setitem__(self, k: int, v: int): print("set", end=" ")
C(T(1, 9)).m(b=T(2, 2), a=T(3, 3))      # the receiver comes last with keyword arguments out of order
print("|", end=" ")
c = C(1)
c[T(1, 0)] = T(2, 7)                    # user __setitem__: the value is evaluated first in Python (lists and dicts are right)
print("|", end=" ")
a = sum([T(1, 1)], T(2, 2))             # start before the iterable
print("|", end=" ")
b = sorted([T(1, 3), T(2, 1)], key=lambda q: T(3, q), reverse=bool(T(4, 1)))
print("|")
