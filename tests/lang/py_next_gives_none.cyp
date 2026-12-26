# None from __next__ is an element, not the end
class Slots:
    v: list[int | None]
    i: int
    def __init__(self, v: list[int | None]) -> None:
        self.v = v
        self.i = 0
    def __iter__(self) -> "Slots":
        return self
    def __next__(self) -> int | None:
        if self.i == len(self.v):
            raise StopIteration
        self.i += 1
        return self.v[self.i - 1]

n = 0
for x in Slots([1, None, 3]):
    n += 1
    print("loop", x)
it = iter(Slots([None, 5]))
print(next(it), next(it))
print([x is None for x in Slots([4, None])], n)
