# Loops that add up small numbers: the additions are tested once in front of the loop. Python computes the same.
def by_list(xs: list[int], p: int) -> int:
    total = 0
    for x in xs: total += (x & 0xFFFF) ^ p
    return total
def signs(xs: list[int]) -> tuple[int, int, int]:
    up = 0
    down = 0
    n = 0
    for x in xs:
        if x % 3 == 0: up += x % 1000
        else:
            down -= x % 1000
            if x & 1: down += 1
        n += 1
    return (up, down, n)
def both(xs: list[int], ys: list[int]) -> int:
    t = 5
    for x, y in zip(xs, ys):
        d = x % 100 - y % 100
        t += d * d
    return t
def by_index(xs: list[int], n: int) -> int:
    t = 0
    for i in range(n): t += xs[i] % 1000 - i
    return t
def used_inside(xs: list[int]) -> int:
    t = 0
    seen = 0
    for x in xs:
        t += x % 7
        if t > 50: seen += 1
    return t * 1000 + seen
def nested(xs: list[int]) -> int:
    t = 0
    for i in range(5):
        for x in xs: t += (x % 10) * i
        t += i
    return t
def backwards(n: int) -> int:
    t = 0
    for i in range(n, 0, -3): t += i % 11
    return t
def empty() -> int:
    t = 7
    for x in []: t += 1
    for i in range(0): t += 1
    return t
def early(xs: list[int], stop: int) -> int:
    t = 0
    for x in xs:
        if x == stop: break
        t += x & 255
    return t
def main():
    xs = [i * i * 7 + i for i in range(1000)]
    ys = [i * 13 % 1009 for i in range(700)]
    print(by_list(xs, 3), by_list([], 1), by_list([5], 9))
    print(signs(xs), signs([]))
    print(both(xs, ys), both(ys, xs), both([], ys))
    print(by_index(xs, 1000), by_index(xs, 0), by_index(ys, 10))
    try: print(by_index(ys, 701))
    except IndexError: print("index")
    print(used_inside(xs), nested(xs), backwards(1000), backwards(0), empty(), early(xs, xs[500]), early(xs, -1))
    print(sum(x & 15 for x in xs), sum([x % 5 for x in ys]), len([x for x in xs if x & 1]))
    big = 2 ** 40
    for x in xs: big -= x & 1023
    print(big)
main()
