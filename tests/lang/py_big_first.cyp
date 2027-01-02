# The first ones of a sorted dict, iterators that somebody keeps, and what happens when a key is missing or the table changes on the way
from typing import Iterator
def top(d: dict[str, int], n: int) -> list[str]: return sorted(d, key=d.get, reverse=True)[:n]
def least(d: dict[str, int]) -> str: return sorted(d, key=d.get)[0]
def some(keys: list[str], d: dict[str, int], n: int) -> str:
    try: return " ".join(sorted(keys, key=d.get)[:n])
    except TypeError: return "TypeError"
d = {f"k{i}": (i * 37) % 101 for i in range(60)}
print(top(d, 3), least(d), sorted(d, key=d.get)[-1], max(d, key=d.get), min(d, key=d.get), sorted(d.values())[:4], sorted(d.items(), key=lambda x: (x[1], x[0]))[:2])
print(some(list(d), d, 2), some(["k1", "zz", "k2"], d, 2), some(["k3", "k1"], d, 9), some([], d, 1))
e = {"a": 2, "b": 1}
print(sorted(e, key=e.get)[0], next(iter({4})), next(iter(e)), next(iter(e.items())), next(iter(e.values())), next(iter({5: 6}.items())))
it = iter({1})
print(next(it), next(it, -1), next(it, -2))
def changed(kind: int) -> str:
    d = {i: i * 10 for i in range(5)}
    s = {i for i in range(5)}
    seen = 0
    try:
        if kind < 3:
            a = iter(d) if kind == 0 else iter(d.values()) if kind == 1 else iter(d)
            seen += next(a)
            if kind == 2: d[1] = 500                    # no new key
            else: d[77] = 1
            for x in a: seen += x
        elif kind == 3:
            b = iter(d.items())
            k, v = next(b)
            seen += k + v
            del d[3]
            for k, v in b: seen += k + v
        else:
            c = iter(s)
            seen += next(c) * 0
            s.add(99)
            for x in c: seen += 1
    except RuntimeError as e: return f"{kind} {seen} {e}"
    return f"{kind} {seen}"
print([changed(k) for k in range(5)])
def numbers(log: list[str], n: int) -> Iterator[int]:
    try:
        for i in range(n): yield i
    finally: log.append(f"end {n}")
log: list[str] = []
for x in numbers(log, 5):
    if x == 2: break
print(log, next(numbers(log, 3)), sum(numbers(log, 4)), log[:1])
for a, b in zip(numbers(log, 6), iter(d)):
    if a == 1:
        log.append(b)
        break
print(sorted(log))
