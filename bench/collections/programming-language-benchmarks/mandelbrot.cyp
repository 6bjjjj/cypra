# pixel by pixel, plain loops
import sys
from hashlib import md5

ITERATIONS = 50

# Does z = z * z + c stay near 0?
def inside(cr: float, ci: float) -> bool:
    zr, zi, tr, ti = 0.0, 0.0, 0.0, 0.0
    for _ in range(ITERATIONS):
        zi = 2 * zr * zi + ci
        zr = tr - ti + cr
        tr = zr * zr
        ti = zi * zi
        if tr + ti > 4: return False
    return True

def main():
    size = (int(sys.argv[1]) + 7) // 8 * 8
    image = bytes(size * size // 8)                      # a bit for each pixel, the left one in the highest bit
    for y in range(size):
        for x in range(size):
            if inside(2.0 * x / size - 1.5, 2.0 * y / size - 1.0): image[(y * size + x) // 8] |= u8(128 >> x % 8)
    print(f"P4\n{size} {size}\n{md5(image).hexdigest()}")
main()
