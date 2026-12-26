# `for w in words: out.append(f(w))`: when f changes words, out has another length than words had before the loop
def shorten(words: list[str], w: str) -> int:
    if len(words) > 2:
        words.pop()
    return len(w)

def lengthen(words: list[str], w: str) -> int:
    if len(words) < 9:
        words.append(w + "+")
    return len(w)

def main() -> None:
    words = ["a", "bb", "ccc", "dddd", "eeeee"]
    out: list[int] = []
    for w in words:
        out.append(shorten(words, w))
    print(out, words)
    try:
        print("a fifth one", out[4])
    except IndexError as e:
        print("IndexError", e)
    names = ["x", "yy", "zzz", "wwww"]
    got = [shorten(names, w) for w in names]
    try:
        print("a fourth one", got[3])
    except IndexError as e:
        print("IndexError", e, len(got))
    more = ["p", "qq"]
    long = [lengthen(more, w) for w in more]
    total = 0
    for i in range(len(long)):
        total = total * 3 + long[i]
    print(len(long), total, long[-1])
main()
