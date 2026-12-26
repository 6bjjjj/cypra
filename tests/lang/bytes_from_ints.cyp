# Ints that go into bytes: more than CPython allows (a list behind +=), and the numbers that need no check
def add(b: list[u8], n: int):
    b += [n, n + 1]
    b += [1, 2]
def problem(n: int) -> str:
    b = bytearray(b"ab")
    try: add(b, n)
    except ValueError as e: return f"{e} {len(b)}"
    return b.hex()
print(problem(5), problem(255), problem(-1), problem(254))
def fill(n: int) -> list[u8]:
    out: list[u8] = [0] * n
    for i in range(n): out[i] = 65 + i % 26
    for i in range(n): out[i] += 1
    k: u16 = 300
    out[0] = k >> 2
    out[1] = i32(7)
    three: list[u8] = [k - 299, n - n, 9]
    out[2:5] = three
    return out
print(fill(30)[5:].decode(), fill(30)[:6])
try:
    top: u8 = 255
    b = bytearray([1, 2])
    b[0] = top + 1
except OverflowError as e: print(e)
