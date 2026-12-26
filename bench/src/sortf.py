def main():
    seed = 7
    xs: list[float] = []
    for i in range(5000000):
        seed = (seed * 1103515245 + 12345) % 2147483648
        xs.append(seed / 2147483648)
    ys = sorted(xs)
    ps = sorted([(int(x * 1000), x) for x in xs[:1000000]], key=lambda p: (p[0], -p[1]))
    print(f"{ys[0]:.9f} {ys[2500000]:.9f} {ps[10][1]:.9f} {ps[-1][1]:.9f}")

main()
