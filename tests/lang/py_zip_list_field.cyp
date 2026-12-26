# A generator beside a list in zip() gives the field another list: the loop goes on with the old one
from typing import Iterator

class Track:
    def __init__(self, n: int) -> None:
        self.xs = [k * k % 97 for k in range(n)]
    def renew(self, k: int) -> None:
        self.xs = [1000 * k + j for j in range(6000)]

def renewals(t: Track, n: int) -> Iterator[int]:
    for k in range(1, n):
        t.renew(k)
        yield k

def main() -> None:
    t = Track(6000)
    g = renewals(t, 6)
    seen: list[str] = []
    for x, k in zip(t.xs, g):
        seen.append(f"{x}:{k}:{t.xs[1]}")
    print(len(seen), seen)

main()
