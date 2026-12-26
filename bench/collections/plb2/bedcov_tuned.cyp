# radix sort in place as in C, lists of structs that are used again
#
# For each of 1,000,000 random intervals the length of the part that another 1,000,000 cover, with an implicit interval tree: the intervals,
# sorted by their start, are a complete binary search tree as they lie in the list, and each node also holds the largest end of its subtree.
# Node x of level k (leaves: 0) has its children at x - 2**(k-1) and x + 2**(k-1); what would lie behind the end of the list is missing.
import sys

struct Interval:
    st: int
    en: int
    max: int
    data: int

struct Cell:                             # a node on the way down
    x: int
    level: int
    left_done: bool

seed: u32 = 11
# splitmix32
def next_random() -> int:
    global seed
    seed +%= 0x9e3779b9
    z = (seed ^ seed >> 16) *% 0x21f0aaad
    z = (z ^ z >> 15) *% 0x735a2d97
    return int(z ^ z >> 15)

def random_intervals(n: int, bits_st: int, bits_len: int) -> list[Interval]:
    out: list[Interval] = []
    out.reserve(n)
    for i in range(n):
        st = next_random() & (1 << bits_st) - 1
        out.append(Interval(st, st + (next_random() & (1 << bits_len) - 1), 0, i))
    return out

# Sorts a[lo:hi] by the start, 8 bits at a time from bit s down, in place: every element is swapped straight into its bucket.
def insertion_sort(a: list[Interval], lo: int, hi: int):
    for i in range(lo + 1, hi):
        t = a[i]
        j = i
        while j > lo and t.st < a[j - 1].st:
            a[j] = a[j - 1]
            j -= 1
        a[j] = t

def radix_sort(a: list[Interval], lo: int, hi: int, s: int):
    if hi - lo <= 64:
        insertion_sort(a, lo, hi)
        return
    count = [0] * 256
    for i in range(lo, hi): count[a[i].st >> s & 255] += 1
    begin = [0] * 256                    # where the next element of a bucket goes, and where the bucket ends
    end = [0] * 256
    at = lo
    for k in range(256):
        begin[k] = at
        at += count[k]
        end[k] = at
    for k in range(256):
        while begin[k] < end[k]:
            t = a[begin[k]]
            l = t.st >> s & 255
            while l != k:                # t belongs to another bucket: it takes the place of the next element there
                p = begin[l]
                begin[l] = p + 1
                a[p], t = t, a[p]
                l = t.st >> s & 255
            a[begin[k]] = t
            begin[k] += 1
    if s == 0: return
    for k in range(256):
        if count[k] > 1: radix_sort(a, end[k] - count[k], end[k], s - 8)

# Makes a tree of the list; returns the level of the root.
def index(a: list[Interval]) -> int:
    n = len(a)
    radix_sort(a, 0, n, 56)
    last_i, last = 0, 0                  # the rightmost node of the level, and its largest end
    for i in range(0, n, 2):
        a[i].max = a[i].en
        last_i, last = i, a[i].en
    k = 1
    while 1 << k <= n:
        x = 1 << (k - 1)
        for i in range(2 * x - 1, n, 4 * x):
            right = a[i + x].max if i + x < n else last
            a[i].max = max(a[i].en, a[i - x].max, right)
        last_i = last_i - x if last_i >> k & 1 else last_i + x
        if last_i < n: last = max(last, a[last_i].max)
        k += 1
    return k - 1

# Puts the intervals that overlap st..en into found, in their order.
def overlaps(a: list[Interval], root_level: int, st: int, en: int, found: list[Interval], stack: list[Cell]):
    n = len(a)
    found.clear()
    stack.append(Cell((1 << root_level) - 1, root_level, False))
    while stack:
        z = stack.pop()
        if z.level <= 3:                 # a small subtree: look at every node
            first = z.x >> z.level << z.level
            for i in range(first, min(first + (1 << z.level + 1) - 1, n)):
                if a[i].st >= en: break
                if st < a[i].en: found.append(a[i])
        elif not z.left_done:
            y = z.x - (1 << z.level - 1)  # it may lie behind the end
            stack.append(Cell(z.x, z.level, True))
            if y >= n or a[y].max > st: stack.append(Cell(y, z.level - 1, False))
        elif z.x < n and a[z.x].st < en:
            if st < a[z.x].en: found.append(a[z.x])
            stack.append(Cell(z.x + (1 << z.level - 1), z.level - 1, False))

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 1000000
    a1 = random_intervals(n, 28, 14)
    a2 = random_intervals(n, 28, 14)
    root_level = index(a1)
    total = 0
    found: list[Interval] = []
    stack: list[Cell] = []
    for q in a2:
        cov_st, cov_en = 0, 0            # the covered part that may still grow
        overlaps(a1, root_level, q.st, q.en, found, stack)
        for t in found:
            st, en = max(t.st, q.st), min(t.en, q.en)
            if st > cov_en:
                total += cov_en - cov_st
                cov_st, cov_en = st, en
            else: cov_en = max(cov_en, en)
        total += cov_en - cov_st
    print(total)
