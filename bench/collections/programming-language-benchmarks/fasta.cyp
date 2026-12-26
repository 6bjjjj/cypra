# bisect, a text for each line
import sys
from bisect import bisect_right

WIDTH = 60
ALU = ("GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGGGAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGACCAGCCTGGCCAACATGG"
       "TGAAACCCCGTCTCTACTAAAAATACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCAGCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAA"
       "CCCGGGAGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCCAGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA")
IUB = list(zip("acgtBDHKMNRSVWY", [0.27, 0.12, 0.12, 0.27] + [0.02] * 11))
HOMO_SAPIENS = [("a", 0.3029549426680), ("c", 0.1979883004921), ("g", 0.1975473066391), ("t", 0.3015094502008)]

IM = 139968
seed = 42
# The prescribed generator: a number from 0 up to 1
def random() -> float:
    global seed
    seed = (seed * 3877 + 29573) % IM
    return seed / IM

def repeat_fasta(sequence: str, n: int):
    s = sequence + sequence[:WIDTH]
    at = 0
    for left in range(n, 0, -WIDTH):
        some = min(left, WIDTH)
        print(s[at:at + some])
        at = (at + some) % len(sequence)

def random_fasta(table: list[(str, float)], n: int):
    limits: list[float] = []
    total = 0.0
    for _, p in table:
        total += p
        limits.append(total)
    letters = [c for c, _ in table]
    for left in range(n, 0, -WIDTH):
        print("".join(letters[bisect_right(limits, random())] for _ in range(min(left, WIDTH))))

def main():
    n = int(sys.argv[1])
    print(">ONE Homo sapiens alu")
    repeat_fasta(ALU, 2 * n)
    print(">TWO IUB ambiguity codes")
    random_fasta(IUB, 3 * n)
    print(">THREE Homo sapiens frequency")
    random_fasta(HOMO_SAPIENS, 5 * n)
main()
