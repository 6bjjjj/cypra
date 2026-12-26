# Binary search in sorted lists.
#
#   from bisect import bisect_left, insort
#   xs = [1, 3, 5];  print(bisect_left(xs, 3));  insort(xs, 4)
#   i = bisect_left(people, 30, key=lambda p: p.age)
#
# As in Python, `key` is applied to the elements but not to the value searched for; insort applies it to both.

struct _Same:
    def __call__(self, x): return x
_same = _Same()

# A few numbers are not halved: x is compared with all of them, which needs no jump that the processor has to guess. Bit k of `before` says that x
# belongs behind place k. When these bits are the lowest ones without a gap, every way of halving ends at the same place. Otherwise the list is not
# sorted, and the loop below does what Python does. Longer lists are halved as before: in Compress::ArithDecode, 256 places, the way is well guessed,
# and comparing the last 16 places at once made the whole program slower by 38 %.
_FEW = 16

# First index at which x can be inserted: everything before it is < x.
def bisect_left(a, x, lo: int = 0, hi: int? = None, key=_same) -> int:
    if lo < 0: raise ValueError("lo must be non-negative")
    h = hi ?? len(a)
    if isinstance(a, (list[float], list[int])) and isinstance(x, (float, int)) and isinstance(key, _Same):
        if lo < h and h <= len(a) and h - lo <= _FEW:   # in this order: with any two ints, h - lo may leave 64 bits
            before = 0
            for k in range(lo, h): before |= -int(a[k] < x) & (1 << ((k - lo) & 15))
            if before & (before + 1) == 0: return lo + before.bit_count()
    while lo < h:
        mid = (lo + h) // 2
        if key(a[mid]) < x: lo = mid + 1
        else: h = mid
    return lo

# Last index at which x can be inserted: everything before it is <= x.
def bisect_right(a, x, lo: int = 0, hi: int? = None, key=_same) -> int:
    if lo < 0: raise ValueError("lo must be non-negative")
    h = hi ?? len(a)
    if isinstance(a, (list[float], list[int])) and isinstance(x, (float, int)) and isinstance(key, _Same):
        if lo < h and h <= len(a) and h - lo <= _FEW:   # in this order: with any two ints, h - lo may leave 64 bits
            before = 0
            for k in range(lo, h): before |= -int(not (x < a[k])) & (1 << ((k - lo) & 15))
            if before & (before + 1) == 0: return lo + before.bit_count()
    while lo < h:
        mid = (lo + h) // 2
        if x < key(a[mid]): h = mid
        else: lo = mid + 1
    return lo
def bisect(a, x, lo: int = 0, hi: int? = None, key=_same) -> int: return bisect_right(a, x, lo, hi, key)

# Inserts x and keeps the list sorted, before or after equal elements.
def insort_left(a, x, lo: int = 0, hi: int? = None, key=_same): a.insert(bisect_left(a, key(x), lo, hi, key), x)
def insort_right(a, x, lo: int = 0, hi: int? = None, key=_same): a.insert(bisect_right(a, key(x), lo, hi, key), x)
def insort(a, x, lo: int = 0, hi: int? = None, key=_same): insort_right(a, x, lo, hi, key)
