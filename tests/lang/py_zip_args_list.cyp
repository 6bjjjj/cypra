# A later argument of zip() or enumerate() may change the list in front of it
class Row:
    nums: list[int]
    def __init__(self) -> None:
        self.nums = [1, 2]
    def more(self, n: int) -> list[int]:
        for k in range(n):
            self.nums.append(50 + k)
        return [k for k in range(n + 5)]

def grow(xs: list[int], n: int) -> list[int]:
    for k in range(n):
        xs.append(100 + k)
    return [k * k for k in range(n + 3)]

def longer() -> None:
    xs = [1, 2, 3]
    total = 0
    for x, y in zip(xs, grow(xs, 40)):
        total += x * 1000 + y
        if x > 137 or x < 3:
            print("longer", x, y)
    print(total, len(xs))

def shorter() -> None:
    xs = [1, 2, 3, 4, 5, 6]
    print([(x, y) for x, y in zip(xs, [xs.pop() for _ in range(4)])], xs)

def start(xs: list[int]) -> int:
    xs.extend([7, 8, 9])
    return len(xs)

def main() -> None:
    longer()
    shorter()
    xs = [5, 6]
    for i, x in enumerate(xs, start(xs)):
        print("numbered", i, x)
    r = Row()
    print(sum(x * y for x, y in zip(r.nums, r.more(30))))
main()
