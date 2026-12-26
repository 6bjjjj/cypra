# structs in a list, list.sort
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
    for i in range(n):
        st = next_random() & (1 << bits_st) - 1
        out.append(Interval(st, st + (next_random() & (1 << bits_len) - 1), 0, i))
    return out

# Makes a tree of the list; returns the level of the root.
def index(a: list[Interval]) -> int:
    n = len(a)
    a.sort(key=lambda t: t.st)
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

# The intervals that overlap st..en, in their order
def overlaps(a: list[Interval], root_level: int, st: int, en: int) -> list[Interval]:
    n = len(a)
    found: list[Interval] = []
    stack = [Cell((1 << root_level) - 1, root_level, False)]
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
    return found

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 1000000
    a1 = random_intervals(n, 28, 14)
    a2 = random_intervals(n, 28, 14)
    root_level = index(a1)
    total = 0
    for q in a2:
        cov_st, cov_en = 0, 0            # the covered part that may still grow
        for t in overlaps(a1, root_level, q.st, q.en):
            st, en = max(t.st, q.st), min(t.en, q.en)
            if st > cov_en:
                total += cov_en - cov_st
                cov_st, cov_en = st, en
            else: cov_en = max(cov_en, en)
        total += cov_en - cov_st
    print(total)
