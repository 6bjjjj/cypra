# 32 pixels at once
import sys
from hashlib import md5

ITERATIONS = 50
LANES = 32                               # pixels at once: the C compiler puts each step of `for k in range(LANES)` into vectors

# The bits of the pixels first .. first + 31 of a row, the left one in the highest bit: does z = z * z + c stay near 0? What has left never comes
# back, so that it is enough to look at every fifth step whether all pixels are gone.
def pixels(first: int, scale: float, ci: float) -> u32:
    cr = [0.0] * LANES
    zr = [0.0] * LANES
    zi = [0.0] * LANES
    tr = [0.0] * LANES
    ti = [0.0] * LANES
    for k in range(LANES): cr[k] = float(first + k) * scale - 1.5
    for _ in range(ITERATIONS // 5):
        for _ in range(5):
            for k in range(LANES):
                zi[k] = (zr[k] + zr[k]) * zi[k] + ci
                zr[k] = tr[k] - ti[k] + cr[k]
                tr[k] = zr[k] * zr[k]
                ti[k] = zi[k] * zi[k]
        near = 0
        for k in range(LANES): near += int(tr[k] + ti[k] <= 4)
        if near == 0: return 0
    bits: u32 = 0
    for k in range(LANES): bits = bits << 1 | u32(tr[k] + ti[k] <= 4)
    return bits

# Row y of the image, a bit for each pixel
def row(y: int, size: int) -> list[u8]:
    out = bytes(size // 8)
    at = 0
    for x in range(0, size, LANES):
        bits = pixels(x, 2.0 / size, 2.0 / size * y - 1.0)
        for shift in range(24, 24 - min(size - x, LANES), -8):
            out[at] = u8(bits >> shift & 255)
            at += 1
    return out

def main():
    size = (int(sys.argv[1]) + 7) // 8 * 8
    image: list[u8] = []
    for y in range(size): image += row(y, size)
    print(f"P4\n{size} {size}\n{md5(image).hexdigest()}")
