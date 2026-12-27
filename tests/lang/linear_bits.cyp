# Checksums and shift registers in many forms. The compiler follows the bits through the statements (cgen/linear.rs) and does not look for a certain form: with the
# test in front of the shift or behind it, without a branch, with a while loop, with the highest or the lowest bit first, with 8 to 64 bits and with int. Each
# one gives what the same rounds give with a polynomial that the compiler cannot know, and the values that are published for "123456789".
from random import Random

MASK = 0xFFFFFFFF
def low(data: list[u8], c: int, p: int, xor: int) -> int:           # lowest bit first
    for byte in data:
        c ^= int(byte)
        for _ in range(8): c = (c >> 1) ^ (p if c & 1 else 0)
    return c ^ xor
def high(data: list[u8], c: int, p: int, bits: int, xor: int) -> int:    # highest bit first
    for byte in data:
        for k in range(7, -1, -1):
            top = c >> (bits - 1) & 1 ^ int(byte) >> k & 1
            c = (c & (1 << bits - 1) - 1) << 1 ^ (p if top else 0)
    return c ^ xor

def shift_first(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for byte in data:
        c ^= byte
        for _ in range(8):
            odd = c & 1
            c >>= 1
            if odd: c ^= 0xEDB88320
    return c ^ 0xFFFFFFFF
def no_branch(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for byte in data:
        c ^= byte
        for _ in range(8): c = (c >> 1) ^ (0x82F63B78 * (c & 1))
    return ~c
def with_while(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    i = 0
    for i in range(len(data)):
        c ^= u32(data[i])
        k = 8
        while k > 0:
            c = c >> 1 ^ 0xEDB88320 if c % 2 == 1 else c // 2
            k -= 1
    return c ^ 0xFFFFFFFF ^ u32(i & 0)
def number(data: list[u8]) -> int:                          # an int as the state
    crc = 0xFFFFFFFF
    count = 0
    for b in data:
        crc = crc ^ b
        for _ in range(8):
            mask = -(crc & 1)
            crc = (crc >> 1) ^ (0xEDB88320 & mask)
        count += 1
    return crc ^ 0xFFFFFFFF if count == len(data) else -1
def bzip(data: list[u8]) -> int:
    c = 0xFFFFFFFF
    for b in data:
        c ^= b << 24
        for _ in range(8):
            if c & 0x80000000: c = (c << 1 & MASK) ^ 0x04C11DB7
            else: c = c << 1 & MASK
    return c ^ MASK
def bzip_u32(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for b in data:
        c ^= u32(b) << 24
        for _ in range(8): c = (c << 1) ^ (0x04C11DB7 if c >= 0x80000000 else 0)
    return ~c
def ccitt(data: list[u8]) -> int:
    c = 0xFFFF
    for b in data:
        c ^= b << 8
        for _ in range(8):
            c <<= 1
            if c & 0x10000: c ^= 0x11021
    return c
def smbus(data: list[u8]) -> int:
    c = 0
    for b in data:
        c ^= b
        for _ in range(8): c = (c << 1 & 255) ^ (7 if c > 127 else 0)
    return c
def openpgp(data: list[u8]) -> int:
    c = 0xB704CE
    for b in data:
        c ^= b << 16
        for _ in range(8):
            c *= 2
            if c >= 1 << 24: c ^= 0x1864CFB
    return c
def ecma(data: list[u8]) -> u64:
    c: u64 = 0
    for b in data:
        c ^= u64(b) << 56
        for _ in range(8):
            top = c >> 63
            c <<= 1
            if top != 0: c ^= 0x42F0E1EBA9EA3693
    return c
def xz(data: list[u8]) -> u64:
    c: u64 = 0xFFFFFFFFFFFFFFFF
    for b in data:
        c ^= u64(b)
        for _ in range(8): c = c >> 1 ^ 0xC96C5795D7870F42 if c & 1 else c >> 1
    return ~c

# not a checksum from a book, but every bit is a sum of bits, too
def mixed(data: list[u8], c: u32) -> u32:
    for b in data:
        c ^= c << 13
        c ^= c >> 17
        c ^= u32(b) << 11 | u32(b) >> 5
        c ^= c << 5
        c = c >> 7 | c << 25
    return c
def mixed_slowly(data: list[u8], c: u32, a: int, b: int, d: int) -> u32:
    for x in data:
        c ^= c << a
        c ^= c >> b
        c ^= u32(x) << 11 | u32(x) >> 5
        c ^= c << d
        c = c >> 7 | c << 25
    return c
# and these are none: a test of two bits, an addition, a product of two bits of the state
def two_bits(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for byte in data:
        c ^= byte
        for _ in range(8):
            if c & 3: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return c
def two_bits_slowly(data: list[u8], p: u32) -> u32:
    c: u32 = 0xFFFFFFFF
    for byte in data:
        c ^= byte
        for _ in range(8):
            t = c >> 1
            c = t if c & 1 == 0 and c & 2 == 0 else t ^ p
    return c
def carries(data: list[u8]) -> u32:
    c: u32 = 1
    for byte in data:
        c = (c & 0xFFFFFF) + byte
        for _ in range(8): c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
    return c
def carries_slowly(data: list[u8], p: u32) -> u32:
    c: u32 = 1
    for byte in data:
        c = (c & 0xFFFFFF) + byte
        for _ in range(8): c = (c >> 1) ^ (p if c & 1 else 0)
    return c
def registers(n: int) -> str:               # no bytes at all: only the rounds
    out: list[str] = []
    s: u32 = 0xACE1
    for _ in range(n):
        for _ in range(16): s = s >> 1 ^ (0xB400 if s & 1 else 0)
        out.append(str(s))
    return " ".join(out)

def main():
    r = Random(11)
    data = [u8(r.randrange(256)) for _ in range(3000)]
    wrong = 0
    for n in list(range(90)) + [127, 128, 129, 255, 256, 257, 1000, 2999, 3000]:
        part = data[:n]
        crc, bz = low(part, MASK, 0xEDB88320, MASK), high(part, MASK, 0x04C11DB7, 32, MASK)
        wrong += int(int(shift_first(part)) != crc) + int(int(with_while(part)) != crc) + int(number(part) != crc)
        wrong += int(int(no_branch(part)) != low(part, MASK, 0x82F63B78, MASK))
        wrong += int(bzip(part) != bz) + int(int(bzip_u32(part)) != bz)
        wrong += int(ccitt(part) != high(part, 0xFFFF, 0x1021, 16, 0)) + int(smbus(part) != high(part, 0, 7, 8, 0)) + int(openpgp(part) != high(part, 0xB704CE, 0x864CFB, 24, 0))
        for start in [u32(0), u32(1), u32(0xFFFFFFFF), u32(n * 7919)]: wrong += int(mixed(part, start) != mixed_slowly(part, start, 13, 17, 5))
        wrong += int(two_bits(part) != two_bits_slowly(part, 0xEDB88320)) + int(carries(part) != carries_slowly(part, 0xEDB88320))
    wrong += int(mixed_slowly(data, 5, 3, 9, 7) == mixed(data, 5))
    print("wrong:", wrong)
    check = [u8(x) for x in b"123456789"]
    print(hex(int(shift_first(check))), hex(int(no_branch(check))), hex(int(with_while(check))), hex(number(check)))
    print(hex(bzip(check)), hex(int(bzip_u32(check))), hex(ccitt(check)), hex(smbus(check)), hex(openpgp(check)))
    print(f"{ecma(check):x} {xz(check):x}")
    # the same sums for a long text, one byte after the other and all at once
    many = check * 200
    print(f"{ecma(many):x} {xz(many):x}", len(many))
    print(registers(6))
main()
