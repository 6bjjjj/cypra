# list[str] from str.split()
from rng import xs_next, xs_mod

N = 400000                               # BENCH_N
PASSES = 4

# n random words of 3 to 20 letters, each followed by a space
def random_text(n: int) -> str:
    r: u64 = 12345
    text: list[u8] = []
    for _ in range(n):
        r = xs_next(r)
        for _ in range(3 + xs_mod(r, 18)):
            r = xs_next(r)
            text.append(u8(ord("a") + xs_mod(r, 26)))
        text.append(u8(ord(" ")))
    return text.decode()

def main():
    text = random_text(N)
    words = text.split()
    total = 0
    for _ in range(PASSES):
        for w in words: total += len(w) + ord(w[0]) + ord(w[-1])
    print(len(words))
    print(total)
main()
