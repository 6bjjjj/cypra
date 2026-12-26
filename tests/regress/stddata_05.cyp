# Expected: reflected comparison, as in Python: 5 == x calls x.__eq__(5), 5 < x calls x.__gt__(5).
# Happens: error: cannot compare int == Num   (only the left operand's class is looked at)
struct Num:
    v: int
    def __eq__(self, o) -> bool: return self.v == _n(o)
    def __lt__(self, o) -> bool: return self.v < _n(o)
    def __gt__(self, o) -> bool: return self.v > _n(o)
def _n(x) -> int:
    if isinstance(x, Num): return x.v
    else: return x
x = Num(5)
print(x == 5, 5 == x, 4 < x)
