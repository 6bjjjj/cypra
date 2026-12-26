# OrderedDict
import sys
from collections import OrderedDict

class LRU:
    size: int
    entries: OrderedDict[int, int]

    def get(self, key: int) -> int?:
        value = self.entries.get(key)
        if value is not None: self.entries.move_to_end(key)
        return value
    def put(self, key: int, value: int):
        if key in self.entries: self.entries.move_to_end(key)
        elif len(self.entries) == self.size: self.entries.popitem(last=False)
        self.entries[key] = value

# The prescribed random numbers
def lcg(seed: int) -> Iterator[int]:
    while True:
        seed = (1103515245 * seed + 12345) % (1 << 31)
        yield seed

def main():
    size, n = int(sys.argv[1]), int(sys.argv[2])
    cache = LRU(size, OrderedDict())
    a, b = lcg(0), lcg(1)
    hit, missed = 0, 0
    for _ in range(n):
        key = next(a) % (size * 10)
        cache.put(key, key)
        if cache.get(next(b) % (size * 10)) is None: missed += 1
        else: hit += 1
    print(hit)
    print(missed)
main()
