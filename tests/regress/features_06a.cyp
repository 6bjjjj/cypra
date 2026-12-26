# EXPECTED: compile error: x may be None
# ACTUAL:   access violation: the target of a for loop keeps the narrowing from before the loop
class N:
    v: int
def main():
    x: N? = N(5)
    for x in [N(1), None]:
        pass
    print(x.v)
