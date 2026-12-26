# A loop variable that has a value already is the same variable, also when the elements are smaller numbers; without a round it keeps its value
def last(data: bytes) -> int:
    b: int = 99
    for b in data: pass
    return b
def big(data: bytes) -> int:
    b: int = 1 << 40
    t = 0
    for b in data: t += b << 20
    b += 1 << 40
    return t + b
def nested(rows: list[bytes]) -> (int, int):
    x: int = -5
    n = 0
    for r in rows:
        for x in r: n += x
        n = n * 2 + x
    return n, x
def after_crc(data: bytes) -> int:
    c = 0
    for byte in data:
        c ^= byte
        for bit in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return bit
print(last(b"a"), last(b""), last(bytes([255, 0, 200])))
print(big(b"ab"), big(b""))
print(nested([b"ab", b"", b"\xff"]), nested([]), nested([b""]))
print(after_crc(b"123"))
