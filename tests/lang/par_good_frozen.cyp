CRC = [i * 7 % 256 for i in range(256)]
NAMES = ["low", "mid", "high"]
PRICE = {"a": 1.5, "b": 2.0}
def crc(xs: list[int]) -> int:
    c = 0
    for x in xs: c = CRC[(c ^ x) % 256]
    return c
def label(i: int) -> str: return NAMES[i % 3] + str(PRICE["a"])
ts = [spawn crc([i, i + 1]) for i in range(4)]
print([t.join() for t in ts], (spawn label(4)).join())
out = [0] * 8
parallel for i in range(8): out[i] = crc([i])
print(out)
