# Counts the k-mers of a random DNA string in a dict and prints the most frequent ones, for several k (like the k-nucleotide program).


class Random:
    """The minimal standard generator of Park and Miller: every version of this program draws the same numbers."""

    def __init__(self, seed):
        self.state = seed

    def next(self):
        self.state = self.state * 48271 % 2147483647
        return self.state


def make_dna(length, rng):
    bases = "AAACCGGTTT"  # A and T are more frequent than C and G
    return "".join([bases[rng.next() % 10] for _ in range(length)])


def count_kmers(dna, k):
    counts = {}
    for i in range(len(dna) - k + 1):
        kmer = dna[i:i + k]
        counts[kmer] = counts.get(kmer, 0) + 1
    return counts


def main():
    dna = make_dna(1_500_000, Random(7))
    for k in (1, 2, 3, 4, 6, 8, 10):
        counts = count_kmers(dna, k)
        top = sorted(counts.items(), key=lambda item: (-item[1], item[0]))[:5]
        print(f"k={k}: {len(counts)} distinct, " + " ".join(f"{kmer}={n}" for kmer, n in top))
