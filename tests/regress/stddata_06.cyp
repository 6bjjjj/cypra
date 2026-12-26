# Expected: pow(a, b, m) calls a.__pow__(b, m) for a class, and divmod(a, b) calls a.__divmod__(b) when it exists.
# Happens: error: expected int for pow() but got Num; divmod() evaluates // and % separately (two long divisions for BigInt).
struct Num:
    v: int
    def __pow__(self, e: int, m: int = 0) -> Num: return Num(pow(self.v, e, m) if m else self.v ** e)
print(pow(Num(3), 4, 5))
