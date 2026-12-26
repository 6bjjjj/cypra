# Bytes where a number is wanted, numbers looked for in bytes, bytes for the standard output. CPython prints the same.
import sys
print(float(b"1.25"), float(b" -3e2 "), int(b"125"), int(b"-7"), int(b"ff", 16), int(b"101", base=2))
for bad in [b"x1", b"", b"1.5.2"]:
    try: print(float(bad))
    except ValueError: print("no float")
    try: print(int(bad))
    except ValueError: print("no int")
signs = 0
for c in [43, 45, 44, 0]:
    if c in b"+-": signs += 1
    if c not in b"+-,": print(c, "is no sign")
print(signs, 97 in b"abc", 98 in b"")
for c in [256 + 43, -213]:
    try: print(c in b"+-")
    except ValueError as e: print(e)
image = bytearray()
image.append(7)
image.append(255)
image += b"ab"
print(len(image), image[1], sum(image), 255 in image)
flags = bytearray(3)
flags[0] |= 64
flags[2] ^= 5
print(flags[0], flags[1], flags[2])
bit = 3
flags[0] |= 128 >> bit
flags[1] = bit * 20
flags[-1] += bit
print(flags[0], flags[1], flags[2])
out = bytearray()
for i in range(5): out.append(65 + i * bit)
out.insert(0, bit + 60)
out.extend([bit, bit + 1])
out += b"-"
out.extend([bit + 50, 51])
out.extend(range(48, 52))
out[1:3] = [bit + 97, 98]
print(len(out), out.decode(), bytes(out[:3]), sum(out))
def store(n: int) -> str:
    b = bytearray(b"ab")
    try:
        b[1] = n
        b.append(n + 1)
        b.extend([n, 7])
        b.insert(0, n - 1)
        b[0] += n
        return b.hex()
    except ValueError as e: return f"{e}, {b.hex()}"
print(store(5), store(255), store(256), store(-1), store(100), store(0), store(254))
def low(xs: list[int]) -> bytes:
    b = bytearray(len(xs))
    for i in range(len(xs)): b[i] = xs[i] & 255
    for i in range(len(xs)): b[i] = b[i] ^ 1
    return bytes(b)
print(low([1, 255, 256, 257, -1, -256, 10 ** 12]).hex(), sum(low([i * i for i in range(1000)])))
print("before", flush=True)
n = sys.stdout.buffer.write(b"raw \xd8\xa8 bytes\n")
sys.stdout.buffer.flush()
print("behind", n)
