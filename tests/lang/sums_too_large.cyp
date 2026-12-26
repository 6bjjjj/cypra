# A sum of floats in strips (cgen/order.rs) whose whole numbers become too large for 64 bits: the error comes in the same round as without strips.
def large(xs: list[int], k: int) -> str:
    total, n = 0.0, 0
    try:
        for x in xs:
            total += (x * k + 1) * 0.25
            n += 1
    except OverflowError: return f"overflow {n} {total}"
    return f"{n} {total}"
for at in (0, 9, 31, 32, 77, 299):
    xs = [3] * 300
    xs[at] = 2 ** 61 + 5
    print(large(xs, 4), large(xs, 5))
