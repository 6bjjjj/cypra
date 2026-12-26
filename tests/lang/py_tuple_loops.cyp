# Loops over tuples and short lists: the order of evaluation, changes of variables in the body, nesting, generators, exceptions
STEPS = (33, 31, 18, 14, -14, -18, -31, -33)
PAIRS = ((1, 0), (0, 1), (-1, 0), (0, -1))
SCALE = 3
MIXED = (1, SCALE * 2, SCALE + 4, -SCALE, 5)
REAL = (0.5, 1.5, -2.25)
MARKS = ("a", "bc", "def", "")
FLAGS = (True, False, True)
count = 0
later = (1, 2, 3)
def next_number() -> int:
    global count
    count += 1
    return count
def noisy(n: int) -> int:
    print("noisy", n)
    if n == 99: raise ValueError("ninety-nine")
    return n * 10
def total(board: list[int], s: int) -> int:
    n = 0
    for d in STEPS:
        if board[s + d] == 1: n += d
    for d in (33, 31, 18, 14): n += board[s + d]
    return n
def swap():
    global later
    for x in later:
        later = (7, 8, 9)
        print("later", x)
    print(later)
def places(x: int, y: int) -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    for dx, dy in PAIRS: out.append((x + dx, y + dy))
    for i, (dx, dy) in enumerate(PAIRS):
        if i % 2: out.append((dx * i, dy * i))
    return out
def lazily(up: int):
    for d in (up - 1, up + 1):
        yield d
    for d in STEPS: yield d
    for d in MIXED: yield d
def early(n: int) -> str:
    for word in (str(n), "x" * n, MARKS[1]):
        for other in (word, word + "!"):
            if len(other) == 4: return other
    else: return "none"
def main():
    board = [i % 3 for i in range(256)]
    print(sum([total(board, s) for s in range(40, 200)]))
    a, b = 1, 2
    for x in (a, b, a + b):
        a += 10
        b -= 1
        print(x, a, b)
    for x in (next_number(), next_number(), next_number()): print("n", x)
    try:
        for x in (noisy(1), noisy(99), noisy(3)): print("never", x)
    except ValueError as e: print("error", e)
    for x in [noisy(1), noisy(2)]: print("list", x)
    swap()
    print(places(4, 5))
    print(list(lazily(16)))
    print(early(1), early(3), early(4), early(9))
    print([d * d for d in STEPS], [m + "." for m in MARKS], [not f for f in FLAGS], [r * 2 for r in REAL], MIXED, sum(MIXED), max(STEPS), STEPS[3], PAIRS[2][0], len(STEPS), STEPS[-1])
    print(18 in STEPS, 19 in STEPS, STEPS == (33, 31, 18, 14, -14, -18, -31, -33), PAIRS[1:3], (0, 1) in PAIRS)
    for x, m in zip(STEPS, MARKS): print(x, m, end=";")
    print()
    for d in STEPS:
        d += 1
        if d > 20: continue
        if d < -20: break
        print(d, end=" ")
    print()
    rows: list[list[int]] = [[1], [2, 3]]
    for r in (rows[0], rows[1], rows[0]): r.append(len(r))
    print(rows)
    keep = []
    for f in (lambda v: v + 1, lambda v: v * 2): keep.append(f(10))
    print(keep)
    for n in (1,): print("one", n)
    objects = {"k": 1}
    for d in (objects, {"z": 2}): d["n"] = len(d)
    print(objects)
main()
