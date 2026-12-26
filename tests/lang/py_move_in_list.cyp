# xs.insert(i, xs.pop(k)) moves an element inside of the list, and xs[a:b + 1] = xs[b:a - 1:-1] turns a part around: both have a short way of
# their own in list.h. Every place, also outside of the list.
class Card:
    def __init__(self, name: str): self.name = name
    def __repr__(self) -> str: return self.name
def tries(f, *a) -> str:
    try: return f(*a)
    except (IndexError, ValueError) as e: return type(e).__name__
def carry(xs: list[int], to: int, at: int) -> str:
    xs.insert(to, xs.pop(at))
    return str(xs)
def carry_last(xs: list[str], to: int) -> str:
    xs.insert(to, xs.pop())
    return str(xs)
def carry_card(xs: list[Card], to: int, at: int) -> str:
    xs.insert(to, xs.pop(at))
    return str(xs)
def to_end(xs: list[int], at: int) -> str:                    # len(xs) is worked out before the element is taken
    xs.insert(len(xs), xs.pop(at))
    return str(xs)
def own(n: int, rounds: int) -> list[int]:                    # a list that nobody else knows
    xs = [i * i for i in range(n)]
    for i in range(rounds): xs.insert(i * 5 % (n + 2) - 1, xs.pop(i * 3 % n))
    return xs[:]
def two_lists(xs: list[int], ys: list[int]) -> str:
    xs.insert(0, ys.pop(0))
    return f"{xs} {ys}"
for n in (0, 1, 2, 3, 5):
    for to in range(-n - 2, n + 3): print(*[tries(carry, list(range(10, 10 + n)), to, at) for at in range(-n - 1, n + 2)], sep=" | ")
    print(*[tries(carry_last, [chr(97 + i) for i in range(n)], to) for to in range(-n - 1, n + 2)], tries(to_end, list(range(n)), 0))
for n in (9, 10, 17, 18, 33, 34, 65, 66, 80, 200):
    a, b, d = list(range(n)), [str(i) for i in range(n)], [Card(f"c{i}") for i in range(n)]
    for to, at in ((0, n - 1), (n - 1, 0), (1, n - 2), (n // 2, 0), (2, 5), (5, 2), (-1, 3), (n, 1), (4, 4)):
        carry(a, to, at)
        carry_card(d, to, at)
        b.insert(to, b.pop(at))
    print(a, "".join(b), [x.name for x in d] == b, own(n, 50))
print(two_lists([1, 2], [3, 4]))
same = [1, 2, 3]
print(two_lists(same, same))
small = bytearray(range(40))
for i in range(30): small.insert(i * 7 % 41, small.pop(i * 11 % 40))
print(sum([int(x) * i for i, x in enumerate(small)]), [int(x) for x in small])

def front(xs: list[int], b: int) -> str:
    xs[:b + 1] = xs[b::-1]
    return str(xs)
def part(xs: list[int], a: int, b: int) -> str:
    xs[a:b + 1] = xs[b:a - 1:-1]
    return str(xs)
def whole(xs: list[int]) -> str:
    xs[:] = xs[::-1]
    return str(xs)
def other(xs: list[int], a: int, b: int, c: int, d: int) -> str:
    xs[a:b] = xs[c:d:-1]
    return str(xs)
def flips(n: int) -> int:                                      # a list that nobody else knows
    xs, k = [(i * 7 + 3) % n for i in range(n)], 0
    while xs[0] != 0 and k < 1000:
        first = xs[0]
        xs[:first + 1] = xs[first::-1]
        k += 1
    return k * 1000 + xs[-1]
for n in (0, 1, 2, 5, 8):
    xs = list(range(n))
    print([front(xs[:], b) for b in range(-n - 1, n + 2)], whole(xs[:]))
    for a in range(-n - 1, n + 2): print([part(xs[:], a, b) for b in range(-n - 1, n + 2)])
for a in range(-5, 6):
    for b in range(-5, 6): print(*[other(list(range(4)), a, b, c, d) for c in (-5, -1, 0, 2, 3, 4) for d in (-6, -4, -1, 0, 1, 4)])
print([flips(n) for n in range(2, 40)])
names = ["a", "b", "c", "d", "e"]
names[1:4] = names[3:0:-1]
print(names)
