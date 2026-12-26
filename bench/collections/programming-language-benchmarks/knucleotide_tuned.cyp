# two bits a letter, a table made for the task
import sys

LETTERS = "ACTG"                         # the code of a letter is bits 1 and 2 of its character, for small letters as well
COUNT_BITS = 27                          # a slot of the table: the key, a 1, the count; 0 means empty
COUNT: u64 = 0x7FFFFFF

# The codes of the third sequence of the file
def read_sequence(path: str) -> list[u8]:
    with open(path, "rb") as f: text = f.read_bytes()
    at = 0
    while True:                          # to the line that starts with >THREE
        at = text.index(62, at)
        if text[at:at + 6] == b">THREE": break
        at += 1
    at = text.index(10, at) + 1
    n = 0
    for i in range(at, len(text)):       # over the text itself: every character is stored, and the next one covers the end of a line
        c = text[i]
        if c == 62: break
        text[n] = c >> 1 & 3
        n += int(c != 10)
    del text[n:]
    return text

# Where the search for a key starts; the caller cuts off the bits that are too many
@inline
def home(key: u64) -> int: return int((key ^ key >> 7) & 0xFFFFFFFF)

def grow(slots: list[u64]) -> list[u64]:
    mask = 2 * len(slots) - 1
    new = [u64(0)] * (mask + 1)
    for s in slots:
        if s != 0:
            i = home(s >> COUNT_BITS + 1) & mask
            while new[i] != 0: i = (i +% 1) & mask
            new[i] = s
    return new

# The table of all pieces of k letters, at most half full
def count(sequence: list[u8], k: int) -> list[u64]:
    slots = [u64(0)] * 16
    used = 0
    keys = (u64(1) << 2 * k) -% 1
    codes: u64 = 0
    for c in sequence[:k - 1]: codes = codes << 2 | u64(c)
    for at in range(k - 1, len(sequence)):
        codes = codes << 2 | u64(sequence[at])
        key = codes & keys
        mask = len(slots) - 1
        i = home(key) & mask
        while True:
            s = slots[i]
            if s >> COUNT_BITS == key << 1 | 1:
                slots[i] = s +% 1
                break
            if s == 0:
                slots[i] = (key << 1 | 1) << COUNT_BITS | 1
                used += 1
                if 2 * used > len(slots): slots = grow(slots)
                break
            i = (i +% 1) & mask
    return slots

def name(key: u64, k: int) -> str: return "".join(LETTERS[int(key >> 2 * i & 3)] for i in range(k - 1, -1, -1))

# The frequencies of all pieces of k letters
def frequencies(sequence: list[u8], k: int) -> str:
    counts = [(int(s & COUNT), name(s >> COUNT_BITS + 1, k)) for s in count(sequence, k) if s != 0]
    return "".join(f"{piece} {100 * n / (len(sequence) - k + 1):.3f}\n" for n, piece in sorted(counts, key=lambda p: (-p[0], p[1])))

# The number of times that a piece occurs
def occurrences(sequence: list[u8], piece: str) -> str:
    key: u64 = 0
    for c in piece: key = key << 2 | u64(LETTERS.index(c))
    slots = count(sequence, len(piece))
    mask = len(slots) - 1
    i = home(key) & mask
    while slots[i] != 0 and slots[i] >> COUNT_BITS != key << 1 | 1: i = (i +% 1) & mask
    return f"{slots[i] & COUNT}\t{piece}"

PIECES = ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]
def main():
    sequence = read_sequence(sys.argv[1])
    for k in 1, 2: print(frequencies(sequence, k))
    for piece in PIECES: print(occurrences(sequence, piece))
