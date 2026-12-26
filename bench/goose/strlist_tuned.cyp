# flat offsets into the text, list[u32]
import bits
from rng import xs_next, xs_mod

N = 400000                               # BENCH_N
PASSES = 4
SPACE: u8 = 32
ONES: u64 = 0x0101010101010101           # a 1 in each of the eight bytes
LOW7: u64 = 0x7F7F7F7F7F7F7F7F

# Which of the 64 bytes from text[at] on are spaces? One bit for each; what lies behind the end counts as space.
@inline
def spaces_at(text: list[u8], at: int) -> u64:
    found: u64 = 0
    if at + 64 <= len(text):
        for k in range(0, 64, 8):
            x = bits.u64_at(text, at + k) ^ ONES *% 32              # a space is a zero byte now
            space = (((x & LOW7) +% LOW7 | x) >> 7 & ONES) ^ ONES   # 1 in every byte that was zero
            found |= (space *% 0x0102040810204080 >> 56) << k       # eight bytes become eight bits
    else:
        for k in range(64):
            if at + k >= len(text) or text[at + k] == SPACE: found |= u64(1) << k
    return found

# The words of a text: word k is text[bounds[2 * k] : bounds[2 * k + 1]]
def split(text: list[u8], room: int) -> list[u32]:
    bounds: list[u32] = []
    bounds.reserve(2 * room)
    before: u64 = 1                      # was the byte in front of this block a space?
    for at in range(0, len(text), 64):
        spaces = spaces_at(text, at)
        edges = spaces ^ (spaces << 1 | before)
        before = spaces >> 63
        while edges:
            bounds.append(u32(at + bits.lowest(edges)))
            edges &= edges -% 1
    if before == 0: bounds.append(u32(len(text)))
    return bounds

def main():
    text: list[u8] = []
    text.reserve(N * 21)                 # a word has at most 20 letters, and a space follows
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        for _ in range(3 + xs_mod(r, 18)):
            r = xs_next(r)
            text.append(u8(97 + xs_mod(r, 26)))
        text.append(SPACE)
    bounds = split(text, N)
    total = 0
    for _ in range(PASSES):
        for k in range(0, len(bounds), 2):
            a, b = int(bounds[k]), int(bounds[k + 1])
            total += b - a + text[a] + text[b - 1]
    print(len(bounds) // 2)
    print(total)
main()
