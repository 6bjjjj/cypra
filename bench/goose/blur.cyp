# list[u8], indexed src[y * W + x]
from rng import xs_next, xs_mod
W = 2048                                 # BENCH_N
PASSES = 16

# A 3x3 Gaussian blur, weights 1 2 1 / 2 4 2 / 1 2 1. The border of dst keeps its values.
def blur(src: list[u8], dst: list[u8]):
    for y in range(1, W - 1):
        for x in range(1, W - 1):
            i = y * W + x
            s = (int(src[i - W - 1]) + 2 * int(src[i - W]) + int(src[i - W + 1])
                 + 2 * int(src[i - 1]) + 4 * int(src[i]) + 2 * int(src[i + 1])
                 + int(src[i + W - 1]) + 2 * int(src[i + W]) + int(src[i + W + 1]))
            dst[i] = u8(s >> 4)

def main():
    a: list[u8] = []
    b: list[u8] = []
    r: u64 = 12345
    for _ in range(W * W):
        r = xs_next(r)
        a.append(u8(xs_mod(r, 256)))
        b.append(0)
    for _ in range(PASSES // 2):
        blur(a, b)
        blur(b, a)
    print(W)
    print(sum(a))
main()
