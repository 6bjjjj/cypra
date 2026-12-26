class Key:
    n: int
def build(k: int) -> dict[Key, int]:
    d: dict[Key, int] = {}
    for i in range(k): d[Key(i)] = i * i
    return d
def total(d: dict[Key, int]) -> int:
    t = 0
    for k in d:
        assert k in d
        t += d[k]
    return t
d = (spawn build(1000)).join()
print(total(d), (spawn total(d)).join())
d[Key(1)] = 5
print(len(d), Key(1) in d)
