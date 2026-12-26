# FIXED in the 12:43 compiler: keyword parameters after *args. (was: error: a *parameter must be the last one)
def f(*pools, repeat: int = 1) -> int: return len(pools) * repeat
print(f(1, 2, repeat=3))
