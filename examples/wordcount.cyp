# Counts words in a text file (or in this file). usage: cypra run examples/wordcount.cyp [path]
import sys


def count_words(path: str) -> dict[str, int]:
    counts: dict[str, int] = {}
    with open(path) as f:
        for line in f:
            for word in line.lower().split():
                word = word.strip(".,!?:;()[]{}\"'")
                if word:
                    counts[word] = counts.get(word, 0) + 1
    return counts


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else __file__
    try:
        counts = count_words(path)
    except FileNotFoundError as e:
        print("cannot read the file:", e)
        exit(1)
    top = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    for word, n in top[:10]:
        print(f"{n:6}  {word}")
