def main():
    seed = 42
    counts: dict[str, int] = {}
    for i in range(5000000):
        seed = (seed * 1103515245 + 12345) % 2147483648
        w = "w" + str(seed % 50000)
        counts[w] = counts.get(w, 0) + 1
    top = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:3]
    print(len(counts), top)

main()
