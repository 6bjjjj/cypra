# expected (Python): 1.0  -- actual: compile error "cannot order float?: it may be None" at `v < best`
# `best` was just assigned a float; every assignment inside the loop is a float too, but the narrowing is dropped at the loop head
def f(xs: list[float]):
    best: float? = None
    best = 2.5
    for v in xs:
        if v < best: best = v
    print(best)
f([3.0, 1.0])
