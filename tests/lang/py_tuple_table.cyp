# A tuple of numbers or texts that is indexed with a variable is a table; errors are those of tuples.
DAYS = (31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
NAMES = ("mon", "tue", "wed", "thu")
HALF = (0.5, -1.25, 2.0)
moving = (1, 2, 3)
def days(m: int) -> int: return DAYS[m - 1]
def name(k: int) -> str: return NAMES[k]
def sums(n: int) -> int:
    t = 0
    for i in range(n): t += (1, 3, 5, 7)[i & 3] * (10, -20, 30)[i % 3] + len(("a", "bc", "def")[-(i % 3) - 1])
    return t
def change(k: int) -> int:
    global moving
    moving = (moving[1], moving[2], moving[0] + k)
    return moving[k % 3]
def local(k: int) -> int:
    DAYS = (k, k + 1, k + 2)
    return DAYS[k % 3]
def tick(log: list[int]) -> int:
    log.append(len(log))
    return len(log) % 3
print([days(m) for m in range(1, 13)], [name(k) for k in range(-4, 4)], sums(100))
print([HALF[k] for k in (0, 1, 2, -1)], [change(k) for k in range(5)], local(4))
log: list[int] = []
print([(5, 6, 7)[tick(log)] for i in range(4)], log)
for f in (lambda: str(days(13)), lambda: name(-5), lambda: str((1, 2, 3)[len(log)])):
    try: print(f())
    except IndexError as e: print("IndexError", e)
for i, c in enumerate("abca"):
    print(("x", "y", "z")[i % 3] + c, end=" ")
print()
