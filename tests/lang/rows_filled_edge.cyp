# Loops of cgen/fills.rs whose sums leave the range of int, or whose lists are too short: the ordinary version has to raise at the same place,
# with the same elements stored before it.
def edge(before: list[int], row: list[int], more: int) -> str:
    try:
        for i in range(len(before) - 1):
            row[i + 1] = max(before[i + 1] + 1, row[i] + more)
        return "ok " + str(row)
    except OverflowError as e:
        return "overflow " + str(e) + " " + str(row)
    except IndexError as e:
        return "index " + str(e) + " " + str(row)

def small(before: list[i32], row: list[i32], more: i32) -> str:
    left = row[0]
    try:
        for i in range(len(before) - 1):
            left = min(min(before[i + 1] + 1, before[i] - more), left - more)
            row[i + 1] = left
        return "ok " + str(row)
    except OverflowError as e:
        return "overflow " + str(e) + " " + str(row)
    except IndexError as e:
        return "index " + str(e) + " " + str(row)

def texts(a: str, b: str, start: int) -> str:
    before = [start + i for i in range(len(a) + 1)]
    row = [0] * (len(a) + 1)
    try:
        for j, y in enumerate(b):
            row[0] = start + j + 1
            for i, x in enumerate(a):
                cost = 0 if x == y else 1
                row[i + 1] = min(before[i + 1] + 1, row[i] + 1, before[i] + cost)
            before, row = row, before
        return "ok " + str(before)
    except OverflowError as e:
        return "overflow " + str(e) + " " + str(row)

def main():
    top = 2**62 - 1 + 2**62
    for more in [0, 1, 5, 2**31, 2**60, 2**62, top]:
        print(edge([0] * 6, [3] * 6, more))
        print(edge([top - 3, top - 2, 7, top - 1, top, 4], [3] * 6, more))
        print(edge([7] * 6, [top - 2] * 6, more))
        print(edge([2**61 - 1] * 6, [2**61 - 1] * 6, more))
        print(edge([2**61] * 6, [-2**61] * 6, more))
        print(edge([4] * 6, [1, 2, 3], more))
        print(edge([4] * 6, [], more))
    m = 2**31 - 1
    for k in [0, 1, 2**14, 2**15, 2**29, 2**30, m]:
        more = i32(k)
        print(small([i32(9)] * 5, [i32(3)] * 5, more))
        print(small([i32(9), i32(m), i32(-m), i32(4), i32(0)], [i32(3)] * 5, more))
        print(small([i32(2**29 - 1)] * 5, [i32(-2**29)] * 5, more))
        print(small([i32(2**29)] * 5, [i32(-2**29 - 1)] * 5, more))
        print(small([i32(9)] * 5, [i32(3)] * 2, more))
    for start in [0, 2**61 - 9, 2**61, top - 9, top - 6]:
        print(texts("kitten", "sitting", start))
        print(texts("sch\u00f6n", "schon", start))
    long: list[int] = [i % 7 for i in range(5000)]
    print(edge(long, [0] * 5000, 2**50)[:40])
    print(edge(long, [0] * 5000, 2**31 - 1)[-40:])

main()
