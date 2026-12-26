# error: a Decimal does not work with a float
from decimal import Decimal
print(Decimal("1.5") * 2.5)
