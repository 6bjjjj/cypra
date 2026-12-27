# Loops that look like a checksum, with something in them that has an effect although its value is known, or that happens in some rounds only.
log: list[int] = []
table = [0, 1]


def note(b: int) -> int:
    log.append(b)
    return 0


def with_call(data: list[u8]) -> int:
    c = 0
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
        c ^= note(b)
    return c


def with_index(data: list[u8]) -> int:
    c = 0
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
        c ^= table[b] & 0
    return c


def walrus_in_known(data: list[u8]) -> int:
    c = 0
    for b in data:
        x = 0
        y = (x := int(b)) * 0
        c ^= x + y
        for _ in range(8):
            c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
    return c


def walrus_after_and(data: list[u8]) -> int:
    c = 0
    for b in data:
        c ^= b
        for _ in range(8):
            if (c & 1) == 1 and (c := c ^ 0x1DB710641) >= 0:
                pass
            c = c >> 1
    return c


def walrus_after_or(data: list[u8]) -> int:
    c = 0
    for b in data:
        c ^= b
        for _ in range(8):
            if (c & 1) == 0 or (c := c ^ 0x1DB710641) < 0:
                pass
            c = c >> 1
    return c


def counter_set(c: u32) -> int:
    for k in range(8):
        c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
        k = 77
    print(c)
    return k


def counter_kept(c: u32) -> int:
    for k in range(8):
        c = (c >> 1) ^ (0xEDB88320 if c & 1 else 0)
    print(c)
    return k


def constant_name(data: list[u8]) -> int:
    c, p = 0, 0xEDB88320
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (p if c & 1 else 0)
    return c


def remainders(n: int) -> int:
    s = 0
    for j in range(n):
        q = j % 5
        t = q
        q = j % 7
        s += t
    return s


def remainders_again(n: int) -> int:
    s = 0
    for j in range(n):
        q = j % 5
        q = q * 2 + j % 3
        s += q
    return s


def main() -> None:
    for n in (1, 40, 200):
        data = [u8(1 + i % 3) for i in range(n)]
        print(with_call(data), len(log), walrus_in_known(data), walrus_after_and(data), walrus_after_or(data), constant_name(data))
        try:
            print(with_index(data))
        except IndexError:
            print("IndexError")
        try:
            print(with_index([u8(200)] + [u8(1)] * n))
        except IndexError:
            print("IndexError")
    print(counter_set(u32(1)), counter_kept(u32(1)))
    for n in (10, 1000, 5000):
        print(remainders(n), remainders_again(n))


main()
