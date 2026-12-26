# one list[f32], column after column
from rng import xs_next, xs_mod
N = 200000                               # BENCH_N
STEPS = 200
# Where the columns start. One list for all: the C compiler sees that they do not overlap and works on four particles at a time.
X, Y, Z, VX, VY, VZ = 0, N, 2 * N, 3 * N, 4 * N, 5 * N

def simulate(f: list[f32]):
    for _ in range(STEPS):
        for i in range(N):
            v = f[VY + i] - 0.0625
            y = f[Y + i] + v
            f[X + i] += f[VX + i]
            f[Z + i] += f[VZ + i]
            # Below the ground: y = -y, v = -v / 2. The factor is chosen (1 or -0.5, both exact), not the product, so that no branch is left.
            f[Y + i] = abs(y)
            f[VY + i] = v * 0.25 * (-2.0 if y < 0 else 4.0)

def main():
    f = [f32(0)] * (6 * N)
    r: u64 = 12345
    for i in range(N):
        r = xs_next(r)
        f[X + i] = f32(xs_mod(r, 1024))
        f[Y + i] = f32(xs_mod(r >> 12, 1024))
        f[Z + i] = f32(xs_mod(r >> 24, 1024))
        f[VX + i] = f32(xs_mod(r >> 36, 256) - 128) / 16
        f[VY + i] = f32(xs_mod(r >> 44, 256) - 128) / 16
        f[VZ + i] = f32(xs_mod(r >> 52, 256) - 128) / 16
    simulate(f)
    total = 0
    for i in range(N): total += int(f[X + i] * 16) + int(f[Y + i] * 16) + int(f[Z + i] * 16)
    print(N)
    print(total)
main()
