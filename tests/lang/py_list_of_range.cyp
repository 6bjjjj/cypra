# Lists made of a range whose length is known when the program is compiled: that loop has no variable of its own
def total(n: int) -> int:
    up = list(range(n))
    return sum(up)
def odd() -> list[int]: return list(range(1, 12, 2))
def down() -> list[int]: return list(range(9, 0, -3))
def turned(n: int) -> list[int]: return list(reversed(range(n)))
def both(n: int) -> int:
    t = 0
    for a, b in zip(list(range(n)), list(range(5, 5 + n))): t += a * b
    return t
def bits(x: int) -> list[int]: return [x >> k & 1 for k in range(8)]
def grown() -> list[int]:
    out: list[int] = []
    for _ in range(3): out.extend(range(4))
    out += list(range(2))
    return out

print(total(8), odd(), down(), turned(6), both(7), bits(181), grown())
print(sum(list(range(5))), len(list(range(3))), list(range(0)), list(range(1)), list(range(2)), list(range(64))[-1], list(range(65))[-1])
print(set(range(4)), tuple(range(3)), sorted(range(5), reverse=True), max(list(range(6))), [*range(3), *range(2)])
