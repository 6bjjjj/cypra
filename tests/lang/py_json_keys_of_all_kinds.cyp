# The keys of a dict that is written as JSON: None, floats that are not finite, members of enums, and what sort_keys does with them
import json
from enum import IntEnum, StrEnum
class Level(IntEnum):
    HIGH = 10
    LOW = 9
class Kind(StrEnum):
    B = "bb"
    A = "aa"
maybe: dict[str | None, int] = {"b": 1, "a": 2}
alone: dict[str | None, int] = {None: 1}
numbers: dict[int | None, str] = {10: "x", 9: "y"}
both: dict[str | None, int] = {"b": 1, None: 2}
for s in [False, True]:
    print(json.dumps(maybe, sort_keys=s), json.dumps(alone, sort_keys=s), json.dumps(numbers, sort_keys=s), json.dumps({None: 1}, sort_keys=s))
    print(json.dumps({Level.HIGH: "x", Level.LOW: "y"}, sort_keys=s), json.dumps({Kind.B: 1, Kind.A: 2}, sort_keys=s))
    print(json.dumps({float("nan"): 1, 2.0: 5}, sort_keys=s), json.dumps({float("inf"): 1, -1.5: 2, float("-inf"): 3}, sort_keys=s, indent=1))
    try: print(json.dumps(both, sort_keys=s))
    except TypeError: print("TypeError")
    for x in [float("inf"), float("nan"), 1.5]:
        try: print(json.dumps({x: 1}, allow_nan=False, sort_keys=s))
        except ValueError as e: print("ValueError", e)
v = json.loads('{"a": 1}')
print(v.get((1, 2)), v.pop((1, 2), 5), (1, 2) in v, v.get(3, "none"))
for key in [(1, 2)]:
    try: v.pop(key)
    except KeyError as e: print("KeyError", e)
    try: print(v[key])
    except KeyError as e: print("KeyError", e)
# an enum with texts or numbers as its second base, and one without
from enum import Enum
class Name(str, Enum):
    B = "bb"
    A = "aa"
class Size(int, Enum):
    L = 10
    S = 9
class Plain(Enum):
    X = "x"
print(json.dumps({Name.B: 1, Name.A: 2}), json.dumps({Name.B: 1, Name.A: 2}, sort_keys=True))
print(json.dumps({Size.L: 1, Size.S: 2}), json.dumps({Size.L: 1, Size.S: 2}, sort_keys=True))
try: print(json.dumps({Plain.X: 1}))
except TypeError as e: print("TypeError", e)
