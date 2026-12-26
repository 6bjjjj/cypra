# The merge step without a jump (cgen/choose.rs): an exception names the statement of the way that was taken, here the second one.
def merge(a: list[int], b: list[int], out: list[int]):
    i, j, k = 0, 0, 0
    while i < len(a) and j < len(b):
        if a[i] <= b[j]:
            out[k] = a[i]
            i += 1
        else:
            out[k] = b[j]
            j += 1
        k += 1

def main(n: int):
    a, b = [x * 2 for x in range(10)], [x * 2 + 1 for x in range(10)]
    merge(a, b, [0] * n)

main(7)
