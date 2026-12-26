# collections.OrderedDict
from collections import OrderedDict
from rng import xs_next, xs_mod
N = 8000000                              # BENCH_N
CAP = N // 8
KEYS = CAP * 2

def main():
    cache: OrderedDict[int, int] = OrderedDict()   # from the least to the most recently used key
    hits, misses, removes = 0, 0, 0
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        a = xs_mod(r, KEYS)
        key = a * a // KEYS              # small keys are more frequent
        value = cache.get(key)
        if xs_mod(r >> 40, 16) == 0:     # an entry becomes invalid
            if value is not None:
                del cache[key]
                removes += 1
        elif value is not None:
            cache[key] = value + 1
            cache.move_to_end(key)
            hits += 1
        else:
            misses += 1
            if len(cache) == CAP: cache.popitem(last=False)
            cache[key] = key % 1000

    walk: u64 = 0
    total = 0
    for key, n in reversed(cache.items()):
        walk = walk *% 31 +% u64(key)
        total += n
    print(hits)
    print(misses)
    print(removes)
    print(len(cache))
    print(walk)
    print(total)
main()
