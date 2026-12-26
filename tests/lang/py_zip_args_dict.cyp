# A later argument of zip() or enumerate() may add keys to a dict or a set in front of it
def learn(d: dict[str, int], words: list[str]) -> list[int]:
    for w in words:
        d[w] = len(d)
    return [10 * k for k in range(len(d) + 1)]

def put(s: set[int], x: int) -> int:
    s.add(x)
    return len(s)

def main() -> None:
    d = {"a": 0, "b": 1}
    try:
        for (k, v), n in zip(d.items(), learn(d, ["c", "e"])):
            print(k, v, n)
    except RuntimeError as e:
        print("RuntimeError", e)
    try:
        print([k + str(n) for k, n in zip(d, learn(d, ["x"]))])
        print([v + n for v, n in zip(d.values(), learn(d, ["y"]))])
    except RuntimeError as e:
        print("RuntimeError", e)
    s = {3, 5}
    try:
        print(sorted([x for i, x in enumerate(s, put(s, 8))]), sorted([i for i, x in enumerate(s, put(s, 9))]))
    except RuntimeError as e:
        print("RuntimeError", e)
main()
