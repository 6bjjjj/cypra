# Many threads need the table of characters and the powers of ten for the first time, all at once. Nobody may see a table that is not complete.
def letters(k: int) -> int:
    text = "éß" + chr(0x3B1 + k % 17) + chr(0x4E00 + k) + "٣" + " x"
    n = 0
    for c in text:
        n = n * 2 + (1 if c.isalpha() else 0)
    return n * 100 + len(text.upper())


def digits(k: int) -> str:
    return str(float("1.2345678901234567e" + str(k * 4 - 250)) * 1.5)


def main() -> None:
    found = parallel [letters(i) for i in range(128)]
    texts = parallel [digits(i) for i in range(128)]
    same = 0
    for i in range(128):
        same += 1 if found[i] == letters(i) and texts[i] == digits(i) else 0
    print(same, found[0], found[127], texts[0], texts[127])


main()
