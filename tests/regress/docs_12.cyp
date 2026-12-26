# EXPECTED (Python): 1, then ValueError / OverflowError / ValueError
# ACTUAL:   IndexError for prod([]); nan inf nan nan without an error
import math
try: print(math.prod([1.5][1:]))
except IndexError as e: print("IndexError", e)
print(math.asin(2), math.exp(1000), math.fmod(1, 0), math.sqrt(-1))
