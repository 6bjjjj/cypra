# WRONG CODE, silent, same cause as bug_14: dead code with a generator expression behind raise/break/return in a for loop
# expected: t1 done, t2 5
# happens:  nothing for t1, "t2 1"
def t1(a: int, ys: list[int]):
    try:
        for i in ys:
            raise ValueError("r")
            a = next((y for y in ys), a)
        print("t1 done")
    except Exception as e: print("END", e)
t1(1, [])
def t2(a: int, ys: list[int]) -> int:
    try:
        for i in ys:
            raise ValueError("r")
            a = next((y for y in ys), a)
        a = 5
    except Exception as e: print("END", e)
    return a
print("t2", t2(1, []))
