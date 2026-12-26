# wrong-result: when two operands or arguments can raise, C's unspecified argument order decides which exception is raised
# expected (CPython): IndexError ZeroDivisionError IndexError ZeroDivisionError IndexError
# happens (gcc, default level): ZeroDivisionError IndexError ZeroDivisionError IndexError ZeroDivisionError
def f(a: int, b: int) -> int: return a + b
def main(xs: list[int], z: int, d: dict[int, int]):
    for k in range(5):
        try:
            if k == 0: f(xs[9], 1 // z)
            if k == 1: f(1 // z, xs[9])
            if k == 2: d = {xs[9]: 1 // z}
            if k == 3: s = str(1 // z) + str(xs[9])
            if k == 4: xs[9] += 1 // z
        except IndexError: print("IndexError", end=" ")
        except ZeroDivisionError: print("ZeroDivisionError", end=" ")
    print()
main([1], 0, {})
