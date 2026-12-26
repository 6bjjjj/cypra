# EXPECTED: 5 and 5
# ACTUAL:   7, then access violation: the same with a class pattern
class Nd:
    nx: Nd?
    v: int
def f(cur: Nd?) -> int:
    match cur:
        case Nd(cur, v): return v
        case _: return -1
print(f(Nd(Nd(None, 7), 5)), "expected 5")
print(f(Nd(None, 5)), "expected 5")
