# Small changes to CRC32 and matmul. Change what you like and run it again:
#   cypra build variants.cyp && ./variants
# The same as normal loops:
#   CYPRA_OFF=crc,dots,products CYPRA_LANES=off cypra build variants.cyp && ./variants
import time

def crc(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            if c & 1: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return ~c

def crc_shift_first(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            low = c & 1
            c >>= 1
            if low: c ^= 0xEDB88320
    return ~c

def crc_no_branch(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    p: u32 = 0xEDB88320
    for b in data:
        c ^= b
        for _ in range(8): c = (c >> 1) ^ (p * (c & 1))
    return ~c

def crc_msb_first(data: list[u8]) -> u32:
    c: u32 = 0xFFFFFFFF
    for b in data:
        c ^= u32(b) << 24
        for _ in range(8):
            if c & 0x80000000: c = (c << 1) ^ 0x04C11DB7
            else: c <<= 1
    return ~c

def crc_and_3(data: list[u8]) -> u32:                     # not a CRC any more
    c: u32 = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            if c & 3: c = (c >> 1) ^ 0xEDB88320
            else: c >>= 1
    return ~c

def matmul(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0

def matmul_half(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[i][j] = s
    return 0

def matmul_counter(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:
    count = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                s += a[i][k] * b[k][j]
                count += 1
            c[i][j] = s
    return count

data = [u8(k * k * 7 % 251) for k in range(4_000_000)]
for name, f in [("crc", crc), ("crc, shift first", crc_shift_first), ("crc, no branch", crc_no_branch), ("crc, MSB first", crc_msb_first), ("crc & 3", crc_and_3)]:
    t = time.perf_counter()
    r = f(data)
    print(f"{name:20}{(time.perf_counter() - t) * 1000:8.1f} ms   {r:08x}")

n = 600
a = [[(i * j % 17) / 7 for j in range(n)] for i in range(n)]
b = [[(i + 2 * j) % 13 / 3 for j in range(n)] for i in range(n)]
for name, g in [("matmul", matmul), ("matmul, * 0.5", matmul_half), ("matmul, counter", matmul_counter)]:
    c = [[0.0] * n for _ in range(n)]
    t = time.perf_counter()
    count = g(a, b, c, n)
    print(f"{name:20}{(time.perf_counter() - t) * 1000:8.1f} ms   {sum(map(sum, c)):.6f} {count}")
