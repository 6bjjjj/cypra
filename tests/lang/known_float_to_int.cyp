# Floats that the C compiler knows already become whole numbers, or the same exceptions as at run time: gcc 13 calculated the processor's instruction
# itself and gave 9223372036854775807 for a number that is too large, and 0 for nan
import math

def whole(v: float) -> int: return int(v)
def lowest(v: float) -> int:
    n = 0
    for i in range(math.floor(v) % 22, 0): n += 1
    return n
def unused(v: float) -> int:
    math.ceil(v)
    return 1

def show(what: str, f, v: float):
    try: print(what, v, f(v))
    except (OverflowError, ValueError) as e: print(what, v, type(e).__name__)

# Python has whole numbers of any size here, so the expected text is not its output
try: print(whole(1e19))
except OverflowError as e: print("OverflowError")
try: print(whole(-1e300))
except OverflowError as e: print("OverflowError")
try: print(whole(float("nan")))
except ValueError as e: print("ValueError")
try: print(whole(math.nan))
except ValueError as e: print("ValueError")
try: print(whole(math.inf), "inf")
except OverflowError as e: print("OverflowError")
try: print(lowest(1.8446744073709552e+19))
except OverflowError as e: print("OverflowError")
try: print(unused(1.8446744073709552e+19))
except OverflowError as e: print("OverflowError")
print(whole(9223372036854774784.0), whole(-9223372036854775808.0), whole(-0.5), whole(5.75), whole(-7.99))
for v in [0.0, -1.5, 9223372036854774784.0, -9223372036854775808.0]:
    show("int", whole, v)
    show("floor", lowest, v)
    show("ceil", unused, v)
