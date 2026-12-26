# open addressing, keys are places in the text
import bits
from rng import xs_next, xs_mod

N = 2000000                              # BENCH_N
MAXW = 20
SPACE: u8 = 32
K1: u64 = 0x9E3779B97F4A7C15
K2: u64 = 0xD6E8FEB86659FD93

struct Word:                             # text[start : start + size]
    start: u32
    size: u32
struct Slot:
    word: Word
    tag: u32                             # the upper half of the hash
    count: i32                           # 0: the slot is free

# A word of 4 to 8 bytes, or the middle of a longer one, is read as two halves that may overlap; a shorter one as three bytes.
@inline
def short_word(text: list[u8], a: int, size: int) -> u64:
    if size >= 4: return u64(bits.u32_at(text, a)) | u64(bits.u32_at(text, a + size - 4)) << 32
    return u64(text[a]) | u64(text[a + size // 2]) << 8 | u64(text[a + size - 1]) << 16

@inline
def hash_word(text: list[u8], w: Word) -> u64:
    a, size = int(w.start), int(w.size)
    h = u64(size) *% K1
    if size > 8:
        for i in range(a, a + size - 8, 8): h = (h ^ bits.u64_at(text, i)) *% K1 ^ h >> 29
        h ^= bits.u64_at(text, a + size - 8)
    else: h ^= short_word(text, a, size)
    h = (h ^ h >> 32) *% K2
    return h ^ h >> 32

@inline
def same(text: list[u8], v: Word, w: Word) -> bool:
    if v.size != w.size: return False
    a, b, size = int(v.start), int(w.start), int(v.size)
    if size <= 8: return short_word(text, a, size) == short_word(text, b, size)
    for i in range(0, size - 8, 8):
        if bits.u64_at(text, a + i) != bits.u64_at(text, b + i): return False
    return bits.u64_at(text, a + size - 8) == bits.u64_at(text, b + size - 8)

def main():
    size = N // 10 + 16
    r: u64 = 12345
    # The vocabulary: MAXW bytes for each word, the last one is its length
    cells = [u8(0)] * (size * MAXW)
    for i in range(size):
        r = xs_next(r)
        n = 3 + xs_mod(r, 12)
        for k in range(i * MAXW, i * MAXW + n):
            r = xs_next(r)
            cells[k] = u8(97 + xs_mod(r, 26))
        cells[i * MAXW + MAXW - 1] = u8(n)
    # A text of N words drawn with a skew towards the front of the vocabulary
    text: list[u8] = []
    for _ in range(N):
        r = xs_next(r)
        a = xs_mod(r, size)
        at = a * a // size * MAXW
        for k in range(at, at + int(cells[at + MAXW - 1])): text.append(cells[k])
        text.append(SPACE)

    words: list[Word] = []
    start = 0
    for i in range(len(text)):
        if text[i] == SPACE:
            if i > start: words.append(Word(u32(start), u32(i - start)))
            start = i + 1
    if start < len(text): words.append(Word(u32(start), u32(len(text) - start)))

    room = 16
    while room < size * 4: room *= 2
    mask = room - 1
    slots = [Slot(Word(0, 0), 0, 0)] * room
    distinct = 0
    for w in words:
        h = hash_word(text, w)
        i, tag = int(h & u64(mask)), u32(h >> 32)
        while slots[i].count != 0 and (slots[i].tag != tag or not same(text, slots[i].word, w)): i = (i + 1) & mask
        if slots[i].count == 0:
            slots[i] = Slot(w, tag, 1)
            distinct += 1
        else: slots[i].count += 1
    total = 0
    for s in slots:
        if s.count > 0: total += int(s.count) * (int(s.word.size) + text[int(s.word.start)])
    print(len(words))
    print(distinct)
    print(total)
main()
