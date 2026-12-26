# Lists of a few million numbers built, filtered and mapped with comprehensions:
# map, filter, zip with a shifted copy, enumerate, chunks made by slicing, a flattening comprehension and generator sums.


def random_numbers(n, seed):
    numbers = []
    for _ in range(n):
        seed = (seed * 1103515245 + 12345) % 2147483648
        numbers.append((seed >> 8) % 1_000_000)
    return numbers


def main():
    values = random_numbers(3_000_000, 2024)
    for step in range(8):
        shifted = [(v * (2 * step + 3) + step) % 1_000_000 for v in values]
        evens = [v for v in shifted if v % 2 == 0]
        odds = [v for v in shifted if v % 2 == 1]
        halves = [v // 2 for v in evens]
        square_sum = sum(v * v for v in odds)
        scaled = [v / 1024 for v in shifted]
        big = [x for x in scaled if x > 500.0]
        mean = sum(big) / len(big)
        above = len([x for x in big if x > mean])
        steps = [b - a for a, b in zip(shifted, shifted[1:])]
        rises = sum(1 for d in steps if d > 0)
        jump = max(steps)
        hits = [i for i, v in enumerate(shifted) if v % 99_991 == step]
        rows = [shifted[i:i + 1000] for i in range(0, len(shifted), 1000)]
        peaks = [max(row) for row in rows]
        flat = [v for row in rows for v in row if v % 3 == 0]
        small = [h for h in halves if h < 1000]
        print(f"step {step}: evens={len(evens)} odds={len(odds)} square_sum={square_sum} big={len(big)} mean={mean:.6f} above={above}")
        print(f"  rises={rises} jump={jump} hits={len(hits)} first={hits[:3]} peaks={sum(peaks)} flat={len(flat)} small={len(small)} small_sum={sum(small)}")


if __name__ == "__main__":
    main()
