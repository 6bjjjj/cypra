# The same loops at the limits of an int: the error comes exactly when the sum leaves the range
def add(start: int, xs: list[i32]) -> str:
    t = start
    n = 0
    try:
        for x in xs: t += x
    except OverflowError: return "overflow"
    return str(t)
def steps(start: int, xs: list[i32]) -> int:
    # how far does it get? The second variable is only right when the first one stops at the right place.
    t = start
    n = 0
    try:
        for x in xs:
            t += x
            n += 1
    except OverflowError: return n
    return -n
def by_index(start: int, xs: list[u8]) -> str:
    t = start
    try:
        for i in range(len(xs)): t += xs[i]
    except OverflowError: return "overflow"
    return str(t)
def main():
    top = 9223372036854775807
    ones: list[i32] = [i32(1)] * 100
    large: list[i32] = [i32(2147483647)] * 1000
    low: list[i32] = [i32(-2147483648)] * 1000
    print(add(top - 100, ones), add(top - 99, ones), add(top, []), add(4611686018427387904, ones), add(4611686018427387903, ones))
    print(add(top - 2147483647 * 1000, large), add(top - 2147483647 * 1000 + 1, large))
    print(add(-top - 1 + 2147483648 * 1000, low), add(-top - 1 + 2147483648 * 1000 - 1, low))
    print(steps(top - 50, ones), steps(top - 100, ones), steps(0, ones), steps(top - 2147483647 * 3, large))
    bytes_: list[u8] = [u8(255)] * 1000
    print(by_index(top - 255000, bytes_), by_index(top - 254999, bytes_), by_index(0, bytes_), by_index(-top - 1, bytes_))
main()
