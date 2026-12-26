# list[i32], appended
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N
PASSES = 8
def main():
    data: list[i32] = []
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        data.append(i32(xs_mod(r, 1000)))
    total = 0
    for p in range(PASSES):
        for x in data: total += x ^ p
    print(len(data))
    print(total)
main()
