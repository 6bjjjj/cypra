# Comparison methods that return something other than bool.
# expected (as Python, needed for boolean masks: a[a > 0]):
#   Vec(xs=[False, True]) Vec(xs=[True, False]) Vec(xs=[False, True]) Vec(xs=[False, True]) Vec(xs=[True, True])
# actual: True True True True True      (compare() in check/exprs.rs passes every result through truthy())
# A chain `0 < a < 2` and `if a > 0:` still need the truth value; `!=` from `__eq__` and swapped forms only for bool results.
class Vec[T]:
    xs: list[T]
    def __gt__(self, o: int) -> Vec[bool]: return Vec([x > o for x in self.xs])
    def __lt__(self, o: int) -> Vec[bool]: return Vec([x < o for x in self.xs])
    def __eq__(self, o: int) -> Vec[bool]: return Vec([x == o for x in self.xs])
    def __ne__(self, o: int) -> Vec[bool]: return Vec([x != o for x in self.xs])
    def __ge__(self, o: int) -> Vec[bool]: return Vec([x >= o for x in self.xs])
v = Vec([1, 2])
print(v > 1, v == 1, v != 1, 1 < v, v >= 1)
# isinstance(x.field, T) in a template is not decided at compile time, isinstance(local, T) is.
# expected: 1 x        actual: error: this function returns str here but int elsewhere
struct A[S]:
    s: S
    def g(self):
        if isinstance(self.s, int): return 1
        else: return "x"
print(A(1).g(), A(1.5).g())
