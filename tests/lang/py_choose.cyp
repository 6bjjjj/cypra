# Conditions that no processor can guess select values without a jump (cgen/choose.rs): the step of a merge, and counting elements with a property.
# Each part prints what Python prints, also where the lists are the same one, an index leaves its list, or a number is as large as an int can be.
from random import Random

def merge(xs: list[int], temp: list[int], left: int, middle: int, right: int) -> None:
    for k in range(left, right + 1): temp[k] = xs[k]
    i, j, k = left, middle + 1, left
    while i <= middle and j <= right:
        if temp[i] <= temp[j]:
            xs[k] = temp[i]
            i += 1
        else:
            xs[k] = temp[j]
            j += 1
        k += 1
    while i <= middle:
        xs[k] = temp[i]
        i += 1
        k += 1

def merge_sort(xs: list[int], temp: list[int], left: int, right: int) -> None:
    if left >= right: return
    middle = (left + right) // 2
    merge_sort(xs, temp, left, middle)
    merge_sort(xs, temp, middle + 1, right)
    merge(xs, temp, left, middle, right)

def merged(a: list[int], b: list[int]) -> list[int]:
    out: list[int] = []
    i, j = 0, 0
    while i < len(a) and j < len(b):
        if a[i] < b[j]:
            out.append(a[i])
            i += 1
        else:
            out.append(b[j])
            j = j + 1
    return out + a[i:] + b[j:]

def merged_down(a: list[float], b: list[float]) -> list[float]:
    out: list[float] = []
    i, j = len(a) - 1, len(b) - 1
    while i >= 0 and j >= 0:
        if not a[i] < b[j]:
            out.append(a[i])
            i -= 1
        else:
            out.append(b[j])
            j -= 1
    return out

def apart(a: list[int], b: list[int], ka: int, kb: int) -> tuple[int, int, int]:
    # each way moves both indexes, by different steps
    i, j, n = 0, 0, 0
    while i < len(a) and j < len(b):
        if a[i] >= b[j]:
            i += 1
            j += 2
            n = i
        else:
            i += 3
            j += 1
            n = kb
    return i, j, n

def in_place(xs: list[int], i: int, j: int, k: int) -> list[int]:
    # the list that is written is the one that is read
    while i < len(xs) and j < len(xs) and k < len(xs):
        if xs[i] <= xs[j]:
            xs[k] = xs[i]
            i += 1
        else:
            xs[k] = xs[j]
            j += 1
        k += 1
    return xs

def fill(a: list[int], b: list[int], out: list[int]) -> int:
    i, j, k = 0, 0, 0
    while i < len(a) and j < len(b):
        if a[i] <= b[j]:
            out[k] = a[i]
            i += 1
        else:
            out[k] = b[j]
            j += 1
        k += 1
    return k

def fill_back(a: list[int], b: list[int], out: list[int], k: int) -> int:
    # places below zero count from the end of the list
    i, j = 0, 0
    while i < len(a) and j < len(b):
        if a[i] < b[j]:
            out[k] = a[i]
            i += 1
        else:
            out[k] = b[j]
            j += 1
        k -= 1
    return k

def too_short(a: list[int], b: list[int], out: list[int]) -> str:
    # the place that is written does not exist after a while: what was written before stays
    try: return f"{fill(a, b, out)} {out}"
    except IndexError as e: return f"{e}: {out}"

def too_short_back(a: list[int], b: list[int], out: list[int], k: int) -> str:
    try: return f"{fill_back(a, b, out, k)} {out}"
    except IndexError as e: return f"{e}: {out}"

def count(flags: list[bool]) -> tuple[int, int]:
    last, n = -1, 0
    for i in range(len(flags)):
        if flags[i]:
            last = i
            n += 1
    return last, n

def count_steps(flags: list[bool], step: int) -> tuple[int, int, int]:
    last, n, no = 2, 1, 0
    for i in range(3, len(flags), 2):
        if flags[i]:
            last = i + step
            n += 1
        else:
            no -= 7
            n += 3
    return last, n, no

def above(xs: list[int], limit: int) -> tuple[int, int, int]:
    first, value, n = -1, 0, 0
    for i in range(len(xs)):
        if xs[i] > limit:
            value = xs[i]
            first = i
            n += 1
    return first, value, n

def edge(xs: list[int], top: int) -> tuple[int, int]:
    # top + 1 does not fit into 64 bits; it is not calculated when no element is above top
    at, n = 0, 0
    for i in range(len(xs)):
        if xs[i] > top:
            at = top + 1
            n += 1
    return at, n

def bits(xs: list[int], k: int) -> tuple[int, int]:
    odd, n = 0, 0
    for i in range(len(xs)):
        if xs[i] >> k & 1:
            odd = xs[i]
            n += 2
        else: n -= 1
    return odd, n

def swap(xs: list[int]) -> tuple[int, int]:
    # the new value of one variable is the old one of the other
    a, b = 1, 2
    for i in range(len(xs)):
        if xs[i] & 1:
            a = b
            b += 1
        else:
            b = a
            a += 1
    return a, b

def halve(xs: list[int], x: int) -> int:
    lo, hi = 0, len(xs)
    while lo < hi:
        mid = (lo + hi) // 2
        if xs[mid] < x: lo = mid + 1
        else: hi = mid
    return lo

def sink(h: list[int], i: int) -> int:
    # from node i of a heap down to a leaf, always to the smaller child
    way, c = 0, 2 * i + 1
    while c < len(h):
        if c + 1 < len(h) and not h[c] < h[c + 1]: c += 1
        h[i] = h[c]
        way = (way * 2 + (c & 1)) % 1000003
        i, c = c, 2 * c + 1
    return way

def sink_pairs(h: list[tuple[int, int]], first: int) -> int:
    # to the larger child, which is looked for from the right
    i, way, c = first, 0, 2 * first + 2
    while c < len(h):
        if c >= 1 and h[c - 1] > h[c]: c -= 1
        way = (way * 3 + (c & 1)) % 1000003
        i, c = c, 2 * c + 2
    return way

def digest(xs: list[int]) -> int:
    h = 7
    for x in xs: h = (h * 31 + x % 1000003) % 1000003
    return h

r = Random(7)
for size in (0, 1, 2, 3, 10, 100, 1000):
    for most in (1, 3, 1000, 2 ** 62):
        xs = [r.randint(-most, most) for _ in range(size)]
        ys = [r.randint(-most, most) for _ in range(size // 2 + 1)]
        want = sorted(xs)
        done = xs[:]
        merge_sort(done, [0] * size, 0, size - 1)
        print(size, most, done == want, merged(want, sorted(ys)) == sorted(xs + ys), digest(merged(xs, ys)))
        fx, fy = [x / 8 for x in xs], [y / 8 for y in ys]
        down = merged_down(sorted(fx), sorted(fy))
        print(down[:3], len(down), apart(xs, ys, 5, -5))
        print(digest(in_place(xs[:], 0, size // 2, size // 3)), halve(want, most // 3), above(xs, most // 2), bits(xs, 0), bits(xs, 5), swap(xs))
        nodes, two = xs[:], [(x % 3, y) for x, y in zip(xs, ys)]
        print([sink(nodes, i) for i in (0, 1, 2, 5)], digest(nodes), [sink_pairs(two, i) for i in (0, 1, 3)])
        flags = [x > most // 2 for x in xs]
        print(count(flags), count_steps(flags, 0), count_steps(flags, -9))

print(merged_down([1.0, float("nan"), 2.0], [float("nan"), 1.5, -0.0]), merged_down([0.0, -0.0], [-0.0, 0.0]))
print(too_short([1, 3, 5, 7], [2, 4, 6, 8], [0] * 5), too_short([1, 3, 5, 7], [2, 4, 6, 8], [0] * 4), too_short([1], [2], []), too_short([3], [2], []), too_short([1, 2], [3], [0, 0]))
print(too_short_back([1, 3, 5], [2, 4, 6], [0] * 4, 3), too_short_back([1, 3, 5], [2, 4, 6], [0] * 4, 1), too_short_back([1, 3, 5], [2, 4, 6], [0] * 4, -1), too_short_back([1], [2], [0] * 4, -5), too_short_back([1], [2], [0] * 4, 4))
big = 9223372036854775807
print(edge([1, 2, big], big), edge([big, -big - 1], big - 1), edge([], big), above([big, -big - 1], -big - 1))

# a sum in one of the two ways that leaves its type raises, and only in the way that is taken
def with_sums(a: list[int], b: list[int], big: int) -> list[int]:
    out: list[int] = []
    i, j = 0, 0
    while i < len(a) and j < len(b):
        if a[i] <= b[j]:
            out.append(big + 1)
            i += 1
        else:
            out.append(big - 1)
            j += 1
    return out
for big in [5, 2 ** 62]: print(with_sums([1, 3], [2, 4], big))
