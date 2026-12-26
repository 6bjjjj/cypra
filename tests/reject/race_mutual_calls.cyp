# error: data race
# The change is three calls away, in a circle of functions
def first(xs: list[int], n: int) -> int: return second(xs, n - 1) if n > 0 else 0
def second(xs: list[int], n: int) -> int: return third(xs, n - 1) + first(xs, n - 2) if n > 0 else 1
def third(xs: list[int], n: int) -> int:
    if n > 5: xs.append(n)
    return first(xs, n - 1) + second(xs, n - 1) if n > 0 else 2
def main():
    shared = [1, 2, 3]
    out = [0] * 8
    parallel for i in range(8): out[i] = first(shared, i)
    print(out)
main()
