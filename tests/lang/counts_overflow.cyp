# What only looks like a counter keeps its test for overflow
TOP = 9223372036854775807

def from_top(xs: list[int]) -> int:
    n = TOP - 2
    for x in xs: n += 1
    return n

def large_steps(xs: list[int]) -> int:
    n = 0
    for x in xs: n += 4611686018427387904
    return n

def goes_on(xs: list[int], start: int) -> int:
    n = 0
    if start > 0: n = start
    for x in xs: n += 1
    return n

def doubled(xs: list[int]) -> int:
    n = 1
    for x in xs:
        for y in xs: n += 1
        n += n
    return n

def tried(f, xs: list[int]) -> str:
    try: return str(f(xs))
    except OverflowError as e: return "too large"

for size in (2, 3, 70):
    xs = list(range(size))
    print(tried(from_top, xs), tried(large_steps, xs), tried(lambda v: goes_on(v, TOP - 2), xs), tried(doubled, xs))
