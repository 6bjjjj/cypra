# Loops over bits that look like a checksum: `c * 2` of a whole number without a sign raises where `c << 1` drops a bit, and no whole number reaches 2 ** 63.


def twice(data: list[u8], first: u32) -> u32:
    c = first
    for b in data:
        c = c ^ (u32(b) << 24)
        for k in range(8):
            if c & 0x80000000 != 0:
                c = (c * 2) ^ 0x04C11DB7
            else:
                c = c * 2
    return c


def shifted(data: list[u8], first: u32) -> u32:
    c = first
    for b in data:
        c = c ^ (u32(b) << 24)
        for k in range(8):
            if c & 0x80000000 != 0:
                c = (c << 1) ^ 0x04C11DB7
            else:
                c = c << 1
    return c


def never(data: list[int]) -> int:
    c = 0xFFFFFFFF
    for b in data:
        c ^= b
        for k in range(8):
            x = -(c & 1)
            if x > 9223372036854775807:
                c = (c >> 1) ^ 0xEDB88320
            else:
                c = c >> 1
    return c


def always(data: list[int]) -> int:
    c = 0xFFFFFFFF
    for b in data:
        c ^= b
        for k in range(8):
            x = -(c & 1)
            if x <= 9223372036854775807:
                c = (c >> 1) ^ 0xEDB88320
            else:
                c = c >> 1
    return c


def main() -> None:
    for n in (0, 1, 33, 400):
        data = [u8(i * 7 % 256) for i in range(n)]
        print(n, shifted(data, 0), shifted(data, 0xFFFFFFFF))
        for first in (0, 0xFFFFFFFF):
            try:
                print(twice(data, u32(first)))
            except OverflowError:
                print("OverflowError")
        print(never([i * 7 % 256 for i in range(n)]), always([i * 7 % 256 for i in range(n)]))


main()
