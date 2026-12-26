# Counter over str.split()
from collections import Counter
from rng import xs_next, xs_mod

N = 2000000                              # BENCH_N

def main():
    size = N // 10 + 16
    r: u64 = 12345
    vocabulary: list[str] = []
    for _ in range(size):
        r = xs_next(r)
        word: list[u8] = []
        for _ in range(3 + xs_mod(r, 12)):
            r = xs_next(r)
            word.append(u8(ord("a") + xs_mod(r, 26)))
        vocabulary.append(word.decode())
    # A text of N words drawn with a skew towards the front of the vocabulary
    drawn: list[str] = []
    for _ in range(N):
        r = xs_next(r)
        a = xs_mod(r, size)
        drawn.append(vocabulary[a * a // size])
    text = " ".join(drawn)

    words = text.split()
    counts = Counter(words)
    print(len(words))
    print(len(counts))
    print(sum(n * (len(w) + ord(w[0])) for w, n in counts.items()))
main()
