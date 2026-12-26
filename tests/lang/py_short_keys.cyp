# Dictionaries and sets with short and long texts as keys, next to tables with other keys
def words(n: int) -> list[str]:
    out: list[str] = []
    x = 7
    for i in range(n):
        x = (x * 1103515245 + 12345) % 2147483648
        out.append("abcdefghijklmnopqrstuvwxyz"[x % 26] * (x // 26 % 4) + str(x % 5000) + "xyz"[: x // 7 % 4])
    return out
def main():
    ws = words(30000)
    counts: dict[str, int] = {}
    seen: set[str] = set()
    lengths: dict[int, int] = {}
    pairs: dict[tuple[str, int], int] = {}
    for w in ws:
        counts[w] = counts.get(w, 0) + 1
        seen.add(w)
        lengths[len(w)] = lengths.get(len(w), 0) + 1
        pairs[(w[:2], len(w))] = pairs.get((w[:2], len(w)), 0) + 1
    print(len(counts), len(seen), sum(counts.values()), sorted(lengths.items()), len(pairs))
    print(sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:5])
    # texts that differ in one place only, with every length around the border of 7 and 8 bytes
    keys: list[str] = []
    for n in range(0, 18):
        keys.append("a" * n)
        for i in range(n):
            keys.append("a" * i + "b" + "a" * (n - i - 1))
            keys.append("a" * i + "\0" + "a" * (n - i - 1))
            keys.append("a" * i + "\x7f" + "a" * (n - i - 1))
    keys += ["é", "éé", "ééé", "éééé", "ا", "اب", "ابج", "ابجد", "日", "日本", "日本語", "𝄞", "𝄞𝄞", "\0", "\0\0", "\0" * 7, "\0" * 8, " ", "  "]
    d = {k: i for i, k in enumerate(keys)}
    print(len(keys), len(d), len(set(keys)))
    assert all(keys[d[k]] == k for k in keys)
    assert all((k + "") in d and (k + "c") not in d for k in keys)
    for k in keys[::3]: d.pop(k, None)
    print(len(d), sum(d.values()), "aaab" in d, "aaa" in d, "ابج" in d)
    built = {"k" + str(i): i for i in range(3000)}
    assert built["k77"] == 77 and built.get("k3000") is None and len(built) == 3000
    # the pieces of a text appear in the right order, and once
    a, b, c = 3, -2.5, True
    print("n" + str(a), "n" + str(b) + "/" + str(c), str(a) + str(a), repr("x") + "y", "<" + str("é") + ">" + str(a + 1), str(None))
    name = "part"
    print(name + str(a), name + ":" + str(a) + ":" + name, len("w" + str(12345)), len("é" + str(7)), ("é" + str(7))[1], ("ab" + str(7))[-1])
    log: list[int] = []
    def step(i: int) -> int:
        log.append(i)
        return i
    print("s" + str(step(1)) + "-" + str(step(2)) + str(step(3)), log)
    try: print("x" + str(step(4)) + str(10 // (step(5) - 5)))
    except ZeroDivisionError as e: print("error", log)
    s = ""
    for i in range(20000): s += "ab" + str(i % 10)
    print(len(s), s[:9], s[-3:])
main()
