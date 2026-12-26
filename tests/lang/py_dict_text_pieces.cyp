# Pieces of a text as keys: looked up without a copy, copied when a table keeps them
import gc

def count(text: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        counts[piece] = counts.get(piece, 0) + 1
    return counts

def count_twice(text: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        if piece in counts: counts[piece] += 1
        else: counts[piece] = 1
    return counts

def count_direct(text: str, k: int) -> dict[str, int]:
    counts: dict[str, int] = {}
    for i in range(0, len(text) - k + 1):
        counts.setdefault(text[i:i + k], 0)
        counts[text[i:i + k]] += 1
    return counts

def different(text: str, k: int) -> int:
    seen: set[str] = set()
    again = 0
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        if piece in seen: again += 1
        seen.add(piece)
    return len(seen) * 1000 + again

# The text goes away, the keys stay
def keys_of(n: int, k: int) -> dict[str, int]:
    text = "".join(chr(97 + (i * i + i // 7) % 26) for i in range(n))
    found: dict[str, int] = {}
    for i in range(0, n - k, 5):
        piece = text[i:i + k]
        found[piece] = i
    return found

def make(n: int) -> str:
    seed, letters = 42, []
    for _ in range(n):
        seed = (seed * 3877 + 29573) % 139968
        letters.append("ACGT"[seed * 4 // 139968])
    return "".join(letters)

def main():
    text = make(3000) * 2
    for k in 1, 2, 3, 7, 8, 9, 14, 15, 16, 17, 18, 20, 23, 24, 25, 31, 32, 33, 40, 63, 64, 65, 100:
        a, b, c = count(text, k), count_twice(text, k), count_direct(text, k)
        print(k, len(a), sum(a.values()), a == b, b == c, list(a) == list(c), max(a.values()), different(text, k))
        # a key that is a text of its own, not a view, finds the same entries
        print(all(a["".join(list(p))] == n for p, n in b.items()), a.get(text[5:5 + k] + "x"), text[-k:] in a)
    # texts that are not ASCII, and ends outside of the text
    other = "\u00e4\u4e2dbc\U0001f600def" * 40
    for k in 3, 15, 16, 21:
        a = count(other, k)
        print(k, len(a), sum(a.values()), a == count_twice(other, k), sorted(a)[0], different(other, k))
    ends: dict[str, int] = {}
    for lo, hi in (-20, 1000), (0, 6000), (5990, 7000), (7000, 8000), (-3, -1), (50, 20), (-6005, 18), (10, 27), (0, 0):
        piece = text[lo:hi]
        ends[piece] = ends.get(piece, 0) + 1
    print([len(p) for p in ends], list(ends.values()))
    d = {text[100:120]: 1}
    try: print(d[text[101:121]])
    except KeyError as e: print("missing", e)
    found = keys_of(20000, 19)
    gc.collect()
    waste = [str(i) * 5 for i in range(20000)]
    print(len(found), sum(found.values()), sorted(found)[:3], len(waste))
    known: dict[str, int] = {}
    for i in range(6): # two assignments, and a use that is not a lookup
        piece = text[i:i + 17]
        if i % 2: piece = text[i:i + 21]
        known[piece] = len(piece)
        last = text[i:i + 17]
        known[last] = i
    print(known, last)
main()
