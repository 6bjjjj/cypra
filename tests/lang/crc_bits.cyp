# CRCs written bit by bit, which the compiler turns into tables and products without carry (cgen/linear.rs): every length, form and polynomial gives
# what the plain rounds give, and the variables of the loops have their last values
from random import Random

def plain(data: list[u8], c: u32, p: u32) -> u32:       # the polynomial is no constant here: these rounds stay as they are
    for byte in data:
        c ^= byte
        for _ in range(8): c = (c >> 1) ^ (p if c & 1 else 0)
    return c

def ieee(data: list[u8], c: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return c
def castagnoli(data: list[u8], c: u32) -> u32:
    for byte in data:
        c = u32(byte) ^ c
        for _ in range(8): c = (c >> 1) ^ 0x82F63B78 if c & 1 else c >> 1
    return c
def modbus(data: list[u8], c: u32) -> u32:              # 16 bits
    for byte in data:
        c ^= u32(byte)
        for _ in range(8): c = c >> 1 ^ (0xA001 if (c & 1) != 0 else 0)
    return c
def ones(data: list[u8], c: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(8):
            if c & 1 == 0: c = c >> 1
            else: c = 0xFFFFFFFF ^ (c >> 1)
    return c
def top(data: list[u8], c: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(8): c = (0 if not c & 1 else 0x80000000) ^ (c >> 1)
    return c
def of_bytes(data: bytes, c: u32) -> u32:
    for byte in data:
        c ^= u32(byte)
        for _ in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return c

# Nearly the same, but not a CRC of whole bytes
def seven(data: list[u8], c: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(7):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return c
def seven_plain(data: list[u8], c: u32, p: u32, rounds: int) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(rounds): c = (c >> 1) ^ (p if c & 1 else 0)
    return c
def other_side(data: list[u8], c: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(8):
            if c & 1: c >>= 1
            else: c = (c >> 1) ^ 0xEDB88320
    return c
def other_plain(data: list[u8], c: u32, p: u32) -> u32:
    for byte in data:
        c ^= byte
        for _ in range(8): c = (c >> 1) ^ (0 if c & 1 else p)
    return c
def with_length(data: list[u8]) -> tuple[u32, int]:
    c: u32 = 0
    n = 0
    for byte in data:
        c ^= byte
        for _ in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
        n += 1
    return c, n

def last_values(data: list[u8]) -> str:
    c: u32 = 0xFFFFFFFF
    byte: u8 = 77
    bit = -1
    for byte in data:
        c ^= byte
        for bit in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return f"{c ^ 0xFFFFFFFF} {byte} {bit}"
def table() -> list[u32]:
    t: list[u32] = []
    for i in range(256):
        c = u32(i)
        for _ in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
        t.append(c)
    return t

def main():
    r = Random(5)
    data = [u8(r.randrange(256)) for _ in range(5000)]
    wrong = 0
    for n in list(range(300)) + [1000, 1023, 1024, 4097, 5000]:
        part = data[:n]
        for start in [u32(0), u32(0xFFFFFFFF), u32(1), u32(0x80000000), u32(r.randrange(1 << 32))]:
            wrong += int(ieee(part, start) != plain(part, start, 0xEDB88320))
            wrong += int(castagnoli(part, start) != plain(part, start, 0x82F63B78))
            wrong += int(modbus(part, start) != plain(part, start, 0xA001))
            wrong += int(ones(part, start) != plain(part, start, 0xFFFFFFFF))
            wrong += int(top(part, start) != plain(part, start, 0x80000000))
            wrong += int(of_bytes(bytes(part), start) != plain(part, start, 0xEDB88320))
            wrong += int(seven(part, start) != seven_plain(part, start, 0xEDB88320, 7))
            wrong += int(other_side(part, start) != other_plain(part, start, 0xEDB88320))
        wrong += int(with_length(part) != (plain(part, 0, 0xEDB88320), n))
        wrong += int(ieee(data[n:], 7) != plain(data[n:], 7, 0xEDB88320))
    print("wrong:", wrong)
    check = [u8(x) for x in b"123456789"]
    print(hex(int(~ieee(check, 0xFFFFFFFF))), hex(int(~castagnoli(check, 0xFFFFFFFF))), hex(int(modbus(check, 0xFFFF))))
    print(last_values(check), "|", last_values([]), "|", last_values(data))
    t = table()
    print(t[:4], t[255], sum(int(x) for x in t))
main()
