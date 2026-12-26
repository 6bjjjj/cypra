# texts of k letters in a dict
import sys

# The third sequence of the file, in capital letters
def read_sequence(path: str) -> str:
    lines: list[str] = []
    found = False
    with open(path) as f:
        for line in f:
            if line.startswith(">"):
                if found: break
                found = line.startswith(">THREE")
            elif found: lines.append(line.strip())
    return "".join(lines).upper()

# How often does each piece of k letters occur?
def count(sequence: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(len(sequence) - k + 1):
        piece = sequence[i:i + k]
        counts[piece] = counts.get(piece, 0) + 1
    return counts

def main():
    sequence = read_sequence(sys.argv[1])
    for k in 1, 2:
        counts = count(sequence, k)
        total = sum(counts.values())
        for piece, n in sorted(counts.items(), key=lambda p: (-p[1], p[0])): print(f"{piece} {100 * n / total:.3f}")
        print()
    for piece in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]:
        print(f"{count(sequence, len(piece)).get(piece, 0)}\t{piece}")
main()
