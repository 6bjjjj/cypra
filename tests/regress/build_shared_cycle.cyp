# A circle of functions that only reads the shared list, and changes a list of its own
def even(xs: list[int], n: int) -> int: return xs[n % len(xs)] + odd(xs, n - 1) if n > 0 else 0
def odd(xs: list[int], n: int) -> int:
    mine = [n]
    grow(mine, 3)
    return len(mine) + even(xs, n - 1) if n > 0 else 1
def grow(ys: list[int], n: int):
    if n > 0:
        ys.append(n)
        again(ys, n - 1)
def again(ys: list[int], n: int): grow(ys, n)
def main():
    shared = [1, 2, 3]
    out = [0] * 8
    parallel for i in range(8): out[i] = even(shared, i)
    print(out)
main()
