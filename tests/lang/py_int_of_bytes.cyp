# int() of a part of bytes: a few digits are read at once, everything else goes the long way, with the same result or the same error
def number(data: bytes, a: int, b: int) -> int: return int(data[a:b].decode())
def based(data: bytes, a: int, b: int) -> int: return int(data[a:b].decode(), 10)
def hexed(data: bytes, a: int, b: int) -> int: return int(data[a:b].decode(), 16)

data = b"0 7 42 007 -3 +5  12\t1_000 123456789012345678 1234567890123456789 9223372036854775807 1__2 _1 1_ 12a / : 0x1f -0 99"
starts = [0] + [i + 1 for i in range(len(data)) if data[i] == 32]
total = 0
for a in starts:
    b = a
    while b < len(data) and data[b] != 32: b += 1
    try: print(number(data, a, b), based(data, a, b), end=" ")
    except ValueError as e: print("no:", e, end=" ")
    try: print(hexed(data, a, min(b, a + 12)))
    except ValueError as e: print("not hex")
for a, b in ((0, 0), (2, 4), (1, 4), (3, 6), (4, 5), (5, 3), (0, 1), (len(data) - 2, 500), (-2, 500), (-1, 500)):
    try: print(a, b, number(data, a, b))
    except ValueError as e: print(a, b, "no:", e)
rows = b"".join([str(i * i * 7919 % 1000003).encode() + b"," for i in range(2000)])
at = 0
for i in range(2000):
    end = rows.index(b",", at)
    total += number(rows, at, end) * (i % 7)
    at = end + 1
print(total)
