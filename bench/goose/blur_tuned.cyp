# list[u8] of the exact size, row offsets
from rng import xs_next, xs_mod
W = 2048                                 # BENCH_N
PASSES = 16

# The index is written inside the brackets: made of loop variables, it is checked once, before the loops.
def blur(src: list[u8], dst: list[u8]):
    for y in range(1, W - 1):
        r0 = (y - 1) * W
        r1 = y * W
        r2 = (y + 1) * W
        for x in range(1, W - 1):
            s = (int(src[r0 + x - 1]) + 2 * int(src[r0 + x]) + int(src[r0 + x + 1])
                 + 2 * int(src[r1 + x - 1]) + 4 * int(src[r1 + x]) + 2 * int(src[r1 + x + 1])
                 + int(src[r2 + x - 1]) + 2 * int(src[r2 + x]) + int(src[r2 + x + 1]))
            dst[r1 + x] = u8(s >> 4)

def main():
    a = [u8(0)] * (W * W)
    b = [u8(0)] * (W * W)
    r: u64 = 12345
    for i in range(W * W):
        r = xs_next(r)
        a[i] = u8(xs_mod(r, 256))
    for _ in range(PASSES // 2):
        blur(a, b)
        blur(b, a)
    total = 0
    for v in a: total = total +% int(v)  # +% has no overflow check, so the loop runs in vectors
    print(W)
    print(total)
main()
