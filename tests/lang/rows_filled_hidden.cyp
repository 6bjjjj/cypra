# Loops of cgen/fills.rs in which several places have the same text and different elements: conditions bound the index, or the variable in it is set
# again. A sum that leaves the range of int behind any of them has to raise. The .out is that of a compiler without fills.rs.
def halves(prev: list[int], row: list[int], n: int, k: int, up: int) -> str:
    try:
        for i in range(n):
            if i >= k:
                c = prev[i] + up
            else:
                c = prev[i] + up
            row[i + 1] = max(c, row[i] - 1)
    except OverflowError as e:
        return "overflow " + str(row)
    return str(row)
def halves2(prev: list[int], row: list[int], n: int, k: int) -> str:
    try:
        for i in range(n):
            c = prev[i] + prev[i] if i < k else prev[i] + 1
            row[i + 1] = max(c, row[i] - 1)
    except OverflowError as e:
        return "overflow " + str(row)
    return str(row)
def moved(prev: list[int], row: list[int], n: int) -> str:
    try:
        for i in range(n):
            j = i
            a = prev[j] + 1
            j = i + 4
            b = prev[j] + 1
            row[i + 1] = max(a, b, row[i] - 1)
    except OverflowError as e:
        return "overflow " + str(row)
    return str(row)
def moved2(prev: list[int], row: list[int], n: int) -> str:
    try:
        for i in range(n):
            j = i % 3
            a = prev[j] + 1
            j = 3 + i % 4
            b = prev[j] + 1
            row[i + 1] = max(a, b, row[i] - 1)
    except OverflowError as e:
        return "overflow " + str(row)
    return str(row)
def twice(a: list[int], b: list[int], n: int, k: int) -> str:
    try:
        for i in range(n):
            if i < k:
                a[i + 1] = max(a[i] + 1, 1)
            else:
                a[i + 1] = max(b[i] + b[i], a[i] - 1)
    except OverflowError as e:
        return "overflow " + str(a)
    return str(a)
def twice2(a: list[int], b: list[int], n: int, k: int) -> str:
    try:
        for i in range(n):
            if i >= k:
                a[i + 1] = max(b[i] + b[i], a[i] - 1)
            else:
                a[i + 1] = max(a[i] + 1, 1)
    except OverflowError as e:
        return "overflow " + str(a)
    return str(a)
def small32(prev: list[i32], row: list[i32], n: int, k: int) -> str:
    try:
        for i in range(n):
            if i >= k:
                row[i + 1] = max(prev[i] + i32(1), row[i] - i32(1))
            else:
                row[i + 1] = max(row[i] + i32(1), prev[i] + prev[i])
    except OverflowError as e:
        return "overflow " + str(row)
    return str(row)
def main():
    top = 2**62 - 1 + 2**62
    for bad in [0, 4, 22]:
        prev = [bad + k for k in range(24)]
        prev[bad] = top
        for k in [1, 13]:
            for n in [8, 23]:
                print(bad, k, n, halves(prev, [0] * 24, n, k, 1), halves2(prev, [0] * 24, n, k))
                q, r, z = [2**52 + j for j in range(24)], [2**52 + j for j in range(24)], [2**52 + j for j in range(24)]
                print(twice(q, q, n, k), twice2(r, r, n, k), twice2(z, q, n, k))
                p32 = [i32(j) for j in range(24)]
                p32[bad] = i32(2**31 - 1)
                print(small32(p32, [i32(0)] * 24, n, k), small32([i32(1)] * 24, p32, n, k), small32(p32, p32, n, k))
        for n in [8, 19]:
            print(moved(prev, [0] * 24, n), moved2(prev, [0] * 24, n))

main()
