# The truth of something that may be None: an empty object is false, too, as it is when it cannot be None
class Bag:
    def __init__(self, n: int): self.n = n
    def __len__(self) -> int: return self.n
class Flag:
    def __init__(self, n: int): self.n = n
    def __bool__(self) -> bool: return self.n > 0
def find(n: int) -> Bag | None: return Bag(n) if n >= 0 else None
def flag(n: int) -> Flag | None: return Flag(n) if n >= 0 else None
def words(n: int) -> list[int] | None: return [1] * n if n >= 0 else None
for n in (-1, 0, 1):
    b, f, w = find(n), flag(n), words(n)
    print(n, "yes" if b else "no", "yes" if f else "no", "yes" if w else "no", not b, not f, not w, bool(b), bool(f), bool(w))
    print((b or Bag(7)).n, (f or Flag(8)).n, len(w or [1, 2, 3]))
    if b and f: print("both", b.n, f.n)
    while b:
        print("loop")
        b = None
    print([q.n for q in [find(n), find(1)] if q], any([find(n)]), all([find(n)]))
from collections import deque, OrderedDict
calls = [0]
def next_one() -> Bag | None: # asked once
    calls[0] += 1
    return Bag(calls[0] - 1)
print("some" if next_one() else "none", calls, "some" if next_one() else "none", calls)
q: deque[int] | None = deque()
od: OrderedDict[str, int] | None = OrderedDict()
print("full" if q else "empty", "full" if od else "empty")
if q is not None: q.append(1)
print("full" if q else "empty", not q)
class Holder:
    def __init__(self, bag: Bag | None): self.bag = bag
    def state(self) -> str:
        if self.bag: return f"{len(self.bag)} things"
        return "none" if self.bag is None else "an empty bag"
print([Holder(find(n)).state() for n in (-1, 0, 2)])
