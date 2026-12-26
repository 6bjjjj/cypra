# words packed in one list[u8], ends in list[u32]
from rng import xs_next, xs_mod

N = 2000000                              # BENCH_N
PASSES = 4
SPACE: u8 = 32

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
    # The list owns its bytes: word k is packed[ends[k] : ends[k + 1]]. No branch depends on the text.
    packed = [u8(0)] * (len(text) + 1)
    ends = [u32(0)] * (N + 2)
    n, words = 0, 0
    inside = False
    for c in text:
        letter = c != SPACE
        packed[n] = c
        n += int(letter)
        words += int(letter and not inside)
        ends[words] = u32(n)
        inside = letter
    total = 0
    for _ in range(PASSES):
        for k in range(words):
            a, b = int(ends[k]), int(ends[k + 1])
            total += b - a + packed[a] + packed[b - 1]
    print(words)
    print(total)
main()
