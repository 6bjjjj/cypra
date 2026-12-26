# counts[text[i:i + k]] += 1 and its relatives: pieces as keys that are found by a guess first (textkey.h, keys.rs)
import random

def count(text: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        counts[piece] = counts.get(piece, 0) + 1
    return counts

def count_direct(text: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(len(text) - k + 1):
        counts[text[i:i + k]] = counts.get(text[i:i + k], 0) + 1
    return counts

def count_known(text: str, k: int, keys: list[str]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for x in keys: counts[x] = 0
    i = 0
    while i + k <= len(text):
        counts[text[i:i + k]] += 1
        i += 1
    return counts

# text and length change in the loop, pieces reach over the end and begin in front of the text
def odd(texts: list[str]) -> dict[str, int]:
    counts: dict[str, int] = {}
    n = 1
    s = texts[0]
    for i in range(-20, 60):
        counts[s[i:i + n]] = counts.get(s[i:i + n], 0) + 1
        piece = s[i:n + i]
        counts[piece] = counts.get(piece, 0) + 2
        if i % 7 == 0:
            n = (n * 5 + 3) % 40
            s = texts[(i + 20) % len(texts)]
    return counts

# two tables that take turns, keys that go away and come back, a table that is cleared
def turns(text: str, k: int) -> list[int]:
    a: dict[str, int] = {}
    b: dict[str, int] = {}
    out: list[int] = []
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        a[piece] = a.get(piece, 0) + 1
        b[piece] = b.get(piece, 0) + i
        if i % 11 == 3 and piece in a: del a[piece]
        if i % 1009 == 1000:
            out.append(len(a) * 1000 + sum(b.values()) % 1000)
            a.clear()
        if i % 1500 == 1400: a = dict(b)
    out.append(sum(a.values()))
    out.append(sum(b.values()))
    return out

def same(a: dict[str, int], b: dict[str, int]) -> bool: return list(a.items()) == list(b.items())

def digest(d: dict[str, int]) -> str:
    h = 7
    for key, n in d.items():
        h = (h * 31 + n + len(key)) % 1000000007
        for c in key[:3]: h = (h * 131 + ord(c)) % 1000000007
    return f"{len(d)} {sum(d.values())} {h}"

def main():
    random.seed(5)
    x = 42
    letters: list[str] = []
    for i in range(30000):
        x = (x * 3877 + 29573) % 139968
        letters.append("ACGT"[x * 4 // 139968])
    text = "".join(letters)
    for k in [0, 1, 2, 5, 7, 8, 9, 12, 14, 15, 16, 17, 24, 25, 31, 32, 33, 50]:
        c = count(text, k)
        print(k, digest(c), same(c, count_direct(text, k)), digest(count_known(text, k, list(c))))
    # the keys come again in the order of the table, then in another one, then with changes in between
    twice = text[:20000] + text[:20000] + text[5000:15000] + text[100:9000]
    for k in [11, 13, 20, 40]:
        c = count(twice, k)
        print(k, digest(c), same(c, count_direct(twice, k)), digest(count_known(twice, k, list(c)[::-1])))
    for t in ["", "a", "abcdefghijklmno", "abcdefghijklmnop", "abcdefghijklmnopq", "h\u00e9llo w\u00f6rld, this is no ascii text \u4e2d\u6587 " * 9, "ab\0cd\0" * 30]:
        print([digest(count(t, k)) + " " + digest(count_direct(t, k)) for k in [0, 1, 3, 8, 15, 16, 20]])
    print(sorted(odd([text[:70], "short", "", "exactly sixteen.", text[100:131], "\u00e4\u00f6\u00fc" * 20]).items()))
    for k in [3, 6, 10, 18]: print(turns(text, k))
    try:
        d = {"AC": 1}
        for i in range(10): d[text[i:i + 2]] += 1
    except KeyError as e: print("KeyError", e)
main()
