# a sum that leaves 64 bits in an arm of a merge step: must raise OverflowError, as without the rule
def f(a: list[int], b: list[int], big: int) -> list[int]:
    out: list[int] = []
    i, j = 0, 0
    while i < len(a) and j < len(b):
        if a[i] <= b[j]:
            out.append(big + 1)
            i += 1
        else:
            out.append(big - 1)
            j += 1
    return out

for big in [5, 9223372036854775807]:
    try: print(f([1, 3], [2, 4], big))
    except OverflowError: print("OverflowError")
