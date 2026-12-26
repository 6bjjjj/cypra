# iter(obj) runs nothing yet; min and max compare the first element with nobody; xs.remove(x) runs the __eq__ of the program
from typing import Iterator

class Bag:
    v: list[int]
    def __init__(self, v: list[int]) -> None: self.v = v
    def __iter__(self) -> Iterator[int]:
        for x in self.v:
            print("give", x)
            yield x
class Down:
    n: int
    def __init__(self, n: int) -> None: self.n = n
    def __iter__(self) -> "Down": return self
    def __next__(self) -> int:
        if self.n == 0: raise StopIteration
        self.n -= 1
        print("next", self.n)
        return self.n
class Pages:
    names: list[str]
    def __init__(self) -> None: self.names = ["a", "b"]
    def __iter__(self) -> Iterator[str]: return iter(self.names)
class K:
    k: int
    def __init__(self, k: int) -> None: self.k = k
    def __lt__(self, o: "K") -> bool:
        print(self.k, "<", o.k)
        return self.k < o.k
class Key:
    k: int
    def __init__(self, k: int) -> None: self.k = k
    def __eq__(self, o: object) -> bool:
        if len(log) < 4: log.append(9)
        return isinstance(o, Key) and self.k == o.k

bag = Bag([1, 2, 3])
it = iter(bag)
print("made")
print(next(it))
bag.v.clear()
print(next(it, -1))
down = iter(Down(3))
print("made", next(down), [x for x in down])
p = iter(Pages())
print(next(p), next(p), next(p, "end"))

print(min([K(5), K(3), K(4)]).k, max([K(5), K(3), K(8)]).k, min([K(1)]).k)
print(min((2, K(1)), (1, K(2)))[0], min([(2, K(1)), (1, K(2))])[0], min([[3, 1], [2, 9]]), max([4, 9, 2]), min(["b", "a"]))
try: min([K(1)][1:])
except ValueError as e: print("empty")

log = [1, 2]
ls = [Key(1), Key(2)]
two = Key(2)
n = 0
for x in log:
    if n == 0: ls.remove(two)
    n += 1
print(n, len(log), len(ls))
