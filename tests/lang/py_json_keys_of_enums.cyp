# Members of enums as keys: numbers among them are sorted as numbers, and allow_nan looks at them, too
import json
from enum import Enum, IntEnum
class Level(float, Enum):
    HIGH = 10.5
    LOW = 9.5
class Size(IntEnum):
    BIG = 10
    SMALL = 9
class Odd(float, Enum):
    NAN = float("nan")
    ONE = 1.0
class Plain(Enum):
    A = 1
print(json.dumps({Level.HIGH: 1, Level.LOW: 2}, sort_keys=True), json.dumps({Size.BIG: 1, Size.SMALL: 2}, sort_keys=True), json.dumps({Level.HIGH: 1, Level.LOW: 2}))
print(json.dumps({Odd.ONE: 1}, allow_nan=False))
for f in (lambda: json.dumps({Odd.NAN: 1}, allow_nan=False), lambda: json.dumps({Plain.A: 1}), lambda: json.dumps({Plain.A: 1}, sort_keys=True)):
    try: print(f())
    except (ValueError, TypeError) as e: print(type(e).__name__)
