# open addressing, words up to 15 bytes in the table
import bits
from hints import prefetch
from rng import xs_next, xs_mod

N = 2000000                              # BENCH_N
CELL = 16                                # bytes of a word in the vocabulary: letters, a space, and at the end the number of both
BATCH = 32                               # so many places in memory are asked for before the first one is used
SPACE: u8 = 32
ONES: u64 = 0x0101010101010101           # a 1 in each of the eight bytes
LOW7: u64 = 0x7F7F7F7F7F7F7F7F

# Words of 3 to 14 random letters
def vocabulary(size: int, r: u64) -> (list[u8], u64):
    cells = [u8(0)] * (size * CELL)
    for i in range(size):
        at = i * CELL
        r = xs_next(r)
        end = at + 3 + xs_mod(r, 12)
        for k in range(at, end):
            r = xs_next(r)
            cells[k] = u8(97 + xs_mod(r, 26))
        cells[end] = SPACE
        cells[at + CELL - 1] = u8(end - at + 1)
    return (cells, r)

# N words drawn with a skew towards the front of the vocabulary; returns the text, which is followed by zeros, and its length
def random_text(cells: list[u8], size: int, r: u64) -> (list[u8], int):
    text = [u8(0)] * (N * CELL + CELL)
    n = 0
    places = [0] * BATCH
    for first in range(0, N, BATCH):
        some = min(BATCH, N - first)
        for k in range(some):
            r = xs_next(r)
            a = xs_mod(r, size)
            places[k] = a * a // size * CELL
            prefetch(cells, places[k])
        for k in range(some):
            at = places[k]
            for j in range(CELL): text[n + j] = cells[at + j]       # always a whole cell: the next word covers the rest
            n += int(cells[at + CELL - 1])
    for j in range(CELL): text[n + j] = 0
    return (text, n)

# Which of the 64 bytes from text[at] on are spaces? One bit for each; what lies behind the end counts as space.
@inline
def spaces_at(text: list[u8], at: int, end: int) -> u64:
    found: u64 = 0
    if at + 64 <= end:
        for k in range(0, 64, 8):
            x = bits.u64_at(text, at + k) ^ ONES *% 32              # a space is a zero byte now
            space = (((x & LOW7) +% LOW7 | x) >> 7 & ONES) ^ ONES   # 1 in every byte that was zero
            found |= (space *% 0x0102040810204080 >> 56) << k       # eight bytes become eight bits
    else:
        for k in range(64):
            if at + k >= end or text[at + k] == SPACE: found |= u64(1) << k
    return found

# The words of text[:end]: word k is text[bounds[2 * k] : bounds[2 * k + 1]]
def split(text: list[u8], end: int) -> list[u32]:
    bounds: list[u32] = []
    bounds.reserve(2 * N)
    before: u64 = 1                      # was the byte in front of this block a space?
    for at in range(0, end, 64):
        spaces = spaces_at(text, at, end)
        edges = spaces ^ (spaces << 1 | before)
        before = spaces >> 63
        while edges:
            bounds.append(u32(at + bits.lowest(edges)))
            edges &= edges -% 1
    if before == 0: bounds.append(u32(end))
    return bounds

struct Slot:                             # a word: its letters followed by zeros, and in the top byte its length
    lo: u64
    hi: u64
    count: i32                           # 0: the slot is free
FREE = Slot(1, 0, 0)                     # not all zero: the table is written once from end to end, which makes its memory ready

# The word text[a : a + size] as two numbers. Sixteen bytes from a on must exist.
@inline
def word_at(text: list[u8], a: int, size: int) -> (u64, u64):
    if size >= CELL: raise ValueError("a word has more than 15 bytes")
    cut, rest = 64 - 8 * min(size, 8), 8 * max(size - 8, 0)
    return (bits.u64_at(text, a) << cut >> cut, bits.u64_at(text, a + 8) & (u64(1) << rest) -% 1 | u64(size) << 56)

def count(text: list[u8], bounds: list[u32], most: int) -> list[Slot]:
    room = 16
    while room < 2 * most: room *= 2
    mask = room - 1
    slots = [FREE] * room
    words = [FREE] * BATCH
    places = [0] * BATCH
    for first in range(0, len(bounds), 2 * BATCH):
        some = min(BATCH, (len(bounds) - first) // 2)
        for k in range(some):
            a, b = int(bounds[first + 2 * k]), int(bounds[first + 2 * k + 1])
            lo, hi = word_at(text, a, b - a)
            words[k] = Slot(lo, hi, 1)
            h = (lo ^ hi *% 0x9E3779B97F4A7C15) *% 0xD6E8FEB86659FD93
            places[k] = int((h ^ h >> 32) & u64(mask))
            prefetch(slots, places[k])
        for k in range(some):
            w, i = words[k], places[k]
            while slots[i].count != 0 and (slots[i].lo != w.lo or slots[i].hi != w.hi): i = (i + 1) & mask
            if slots[i].count == 0: slots[i] = w
            else: slots[i].count += 1
    return slots

def main():
    size = N // 10 + 16
    cells, r = vocabulary(size, 12345)
    text, n = random_text(cells, size, r)
    bounds = split(text, n)
    distinct, total = 0, 0
    for s in count(text, bounds, size):
        distinct += int(s.count > 0)
        total += int(s.count) * (int(s.hi >> 56) + int(s.lo & 255))
    print(len(bounds) // 2)
    print(distinct)
    print(total)
main()
