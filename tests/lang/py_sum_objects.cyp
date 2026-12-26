# sum() of objects that work with 0, and an empty sum
from fractions import Fraction
from decimal import Decimal
print(sum([Decimal("0.1")] * 3), sum(Decimal(i) for i in range(4)), sum([Fraction(1, 2), Fraction(1, 3)]), sum([Decimal(1)][:0]))
class Money:
    def __init__(self, cents): self.cents = cents
    def __add__(self, o): return Money(self.cents + o.cents)
    def __radd__(self, o): return self
    def __repr__(self): return f"{self.cents / 100:.2f}"
print(sum([Money(150), Money(275)]), sum((Money(i) for i in range(3)), Money(5)))
x = 5
def after():                       # the statements behind such a sum are still those of the module
    global x
    x += 1
    return x
print(after(), after())
