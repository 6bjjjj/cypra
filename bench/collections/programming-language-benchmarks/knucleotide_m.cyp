# the table of knucleotide_tuned, a thread for each length
import sys
from knucleotide_tuned import PIECES, frequencies, occurrences, read_sequence

def main():
    sequence = read_sequence(sys.argv[1])
    # the long pieces first: they take the most time
    parts = parallel [occurrences(sequence, PIECES[4 - i]) if i < 5 else frequencies(sequence, i - 4) for i in range(7)]
    print(parts[5], parts[6], sep="\n")
    for i in range(4, -1, -1): print(parts[i])
