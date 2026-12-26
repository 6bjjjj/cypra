# words: how often each word of a large text occurs.
# The text is shakespeare.txt (a copy of bench/train/shakespeare.txt) repeated REPEAT times. It is lower-cased and split
# at whitespace; the program counts every word and prints the number of distinct words, the number of words and the 20
# most frequent words (equal counts in alphabetical order).

REPEAT = 60


def main():
    with open("shakespeare.txt", encoding="utf-8") as f:
        text = f.read() * REPEAT
    counts: dict[str, int] = {}
    for word in text.lower().split():
        counts[word] = counts.get(word, 0) + 1
    top = sorted(counts.items(), key=lambda item: (-item[1], item[0]))[:20]
    print(f"{len(counts)} distinct words, {sum(counts.values())} words")
    for word, n in top:
        print(f"{n:8} {word}")


if __name__ == "__main__":
    main()
