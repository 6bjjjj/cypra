# A long list of numbers that a generator replaces while the loop still walks over it
from typing import Iterator

N = 10000
def numbers(k: int) -> list[int]:
    return [k] * (N + k)

class Page:
    row: list[int]
    def __init__(self, k: int) -> None:
        self.row = numbers(k)
    def renew(self, k: int) -> None:
        self.row = numbers(k)

def turns(p: Page) -> Iterator[int]:
    for k in range(3, 9):
        p.row = numbers(k)
        yield len(p.row)

def main() -> None:
    p = Page(1)
    p.renew(2)
    total = 0
    for x, n in zip(p.row, turns(p)):
        total += x
        print(x, n)
    print(total, len(p.row), p.row[0])
    print([x * 10 + n % 10 for x, n in zip(p.row, turns(p))])
main()
