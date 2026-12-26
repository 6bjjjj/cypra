# math.hypot of two and more numbers and math.dist to the last digit, and fractions compared and divided with floats: near each other, far apart, tiny, huge, inf and nan
SPECIAL = [0.0, -0.0, 5e-324, 2.2250738585072014e-308, 1e-310, 1.0, 2.0, 3.0, 4.0, 1.7976931348623157e308, float("inf"), float("-inf"), float("nan")]
def cases(R, n):
    for _ in range(n):
        k = R.choice("222233dfff")
        if k == "f":
            a, b = R.randint(-99, 99), R.randint(1, 99)
            x = R.choice([a / b, float(a), R.uniform(-3, 3), R.uniform(-3, 3), 0.5, R.choice(SPECIAL)])
            yield f"f\t{a} {b} {x!r}"; continue
        e = R.choice([0, 0, 0, 1, -1, 5, -5, 20, -40, 150, -150, 290, -290, 300, -300, 307, -308, -320])
        xs = [R.uniform(-1, 1) * 10.0 ** max(-323, min(308, e + R.choice([0, 0, 0, 1, -3, -8, -9]))) for _ in range(R.randint(3, 6) if k == "3" else R.choice([2, 4, 6]) if k == "d" else 2)]
        if R.random() < .05: xs[R.randrange(len(xs))] = R.choice(SPECIAL)
        if R.random() < .1: xs[-1] = xs[0] * R.choice([1.0, -1.0, 0.5, 1 + 2 ** -52])
        yield f"{k}\t{' '.join(map(repr, xs))}"
def known(case, x, y): return None
